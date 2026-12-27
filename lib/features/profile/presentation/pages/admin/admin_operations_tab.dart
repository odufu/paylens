import 'dart:async';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/constants/support_macros.dart';
import 'package:mspay/core/constants/ticket_meta.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/chatbot/presentation/widgets/ticket_timeline_sheet.dart';

/// Shared helper to render a WhatsApp-style customer avatar from `avatar_url`,
/// gracefully falling back to bold initials when no photo exists.
Widget _buildClientAvatar({
  required Map<String, dynamic>? profile,
  required String name,
  double radius = 21,
  Color fallbackBg = AppColors.primaryForest,
  Color fallbackFg = Colors.white,
}) {
  final rawUrl = (profile?['avatar_url'] ?? '').toString().trim();
  final hasUrl = rawUrl.isNotEmpty && (rawUrl.startsWith('http://') || rawUrl.startsWith('https://'));
  final initial = name.trim().isNotEmpty ? name.trim().substring(0, 1).toUpperCase() : 'C';

  if (hasUrl) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: fallbackBg.withValues(alpha: 0.16),
      backgroundImage: NetworkImage(rawUrl),
      onBackgroundImageError: (_, _) {},
      child: const SizedBox.shrink(),
    );
  }
  return CircleAvatar(
    radius: radius,
    backgroundColor: fallbackBg,
    child: Text(
      initial,
      style: TextStyle(
        color: fallbackFg,
        fontWeight: FontWeight.w800,
        fontSize: radius * 0.72,
      ),
    ),
  );
}

/// Compact, mobile-first WhatsApp Web-style Support Desk Console.
/// Zero wasted header height: inline KPI pills + combined Search/Category bar
/// maximize vertical space for conversations on both mobile and desktop.
class AdminOperationsTab extends StatefulWidget {
  final List<Map<String, dynamic>> tickets;
  final List<Map<String, dynamic>> systemTransactions;
  final List<Map<String, dynamic>> allBudgets;
  final bool isLoadingTickets;
  final bool isLoadingTransactions;
  final Future<void> Function() onRefresh;
  final Future<void> Function(String ticketId) onResolveTicket;
  final Future<Map<String, dynamic>?> Function(String vendorRef)? onRequeryTransaction;
  final Future<void> Function(Map<String, dynamic> tx)? onRefundTransaction;
  final Future<void> Function(String txId, String newStatus)? onUpdateTxStatus;
  final void Function(String profileId)? onInspectCustomer;
  final bool isAdminView;

  const AdminOperationsTab({
    super.key,
    required this.tickets,
    required this.systemTransactions,
    this.allBudgets = const [],
    required this.isLoadingTickets,
    required this.isLoadingTransactions,
    required this.onRefresh,
    required this.onResolveTicket,
    this.onRequeryTransaction,
    this.onRefundTransaction,
    this.onUpdateTxStatus,
    this.onInspectCustomer,
    this.isAdminView = false,
  });

  @override
  State<AdminOperationsTab> createState() => _AdminOperationsTabState();
}

class _AdminOperationsTabState extends State<AdminOperationsTab> {
  String _selectedStatusFilter = 'open';
  String _selectedCategoryFilter = 'all';
  String _searchQuery = '';
  Map<String, dynamic>? _activeTicket;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _freshActiveTicket() {
    if (_activeTicket == null) return null;
    final id = _activeTicket!['id']?.toString();
    for (final t in widget.tickets) {
      if (t['id']?.toString() == id) return t;
    }
    return _activeTicket;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeTicket = _freshActiveTicket();

    final openTickets = widget.tickets.where((t) => TicketMeta.isOpen(t['status']?.toString())).toList();
    final unassignedTickets = openTickets.where((t) => (t['assigned_to'] ?? '').toString().isEmpty).toList();
    final reportedTickets = widget.tickets.where((t) => t['status'] == 'escalated').toList();
    final investigatingTickets = widget.tickets.where((t) => t['status'] == 'in_progress').toList();
    final waitingTickets = widget.tickets.where((t) => t['status'] == 'waiting_customer').toList();
    final needsAdminTickets = widget.tickets.where((t) => t['status'] == 'awaiting_admin').toList();
    final resolvedTickets = widget.tickets.where((t) => t['status'] == 'resolved').toList();
    final closedTickets = widget.tickets.where((t) => t['status'] == 'closed').toList();

    final filteredTickets = widget.tickets.where((t) {
      final st = (t['status'] ?? 'escalated').toString();
      final cat = (t['issue_category'] ?? 'general').toString();
      final matchesStatus = _selectedStatusFilter == 'all'
          ? true
          : (_selectedStatusFilter == 'open'
              ? TicketMeta.isOpen(st)
              : (_selectedStatusFilter == 'unassigned'
                  ? (TicketMeta.isOpen(st) && (t['assigned_to'] ?? '').toString().isEmpty)
                  : st == _selectedStatusFilter));
      final matchesCat = _selectedCategoryFilter == 'all' || cat == _selectedCategoryFilter;

      bool matchesSearch = true;
      if (_searchQuery.isNotEmpty) {
        final query = _searchQuery.toLowerCase();
        final name = (t['profiles']?['full_name'] ?? '').toString().toLowerCase();
        final email = (t['profiles']?['email'] ?? '').toString().toLowerCase();
        final phone = (t['profiles']?['phone'] ?? '').toString().toLowerCase();
        final title = (t['title'] ?? '').toString().toLowerCase();
        final id = (t['id'] ?? '').toString().toLowerCase();
        matchesSearch = name.contains(query) ||
            email.contains(query) ||
            phone.contains(query) ||
            title.contains(query) ||
            id.contains(query) ||
            TicketMeta.categoryLabel(cat).toLowerCase().contains(query);
      }
      return matchesStatus && matchesCat && matchesSearch;
    }).toList();

    // Sort: Open issues first, then newest activity / creation at the very TOP!
    filteredTickets.sort((a, b) {
      final aOpen = TicketMeta.isOpen(a['status']?.toString());
      final bOpen = TicketMeta.isOpen(b['status']?.toString());
      if (aOpen != bOpen) return aOpen ? -1 : 1;
      final aDt = DateTime.tryParse((a['updated_at'] ?? a['created_at'] ?? '').toString()) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bDt = DateTime.tryParse((b['updated_at'] ?? b['created_at'] ?? '').toString()) ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bDt.compareTo(aDt);
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 880;
        final sidebar = _buildChatListSidebar(
          filteredTickets: filteredTickets,
          openCount: openTickets.length,
          unassignedCount: unassignedTickets.length,
          reportedCount: reportedTickets.length,
          investigatingCount: investigatingTickets.length,
          waitingCount: waitingTickets.length,
          needsAdminCount: needsAdminTickets.length,
          resolvedCount: resolvedTickets.length,
          closedCount: closedTickets.length,
          totalCount: widget.tickets.length,
          activeTicket: activeTicket,
          isDark: isDark,
          isMobile: !isDesktop,
        );

        return Container(
          margin: isDesktop ? const EdgeInsets.all(10) : EdgeInsets.zero,
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF11181C) : Colors.white,
            borderRadius: isDesktop ? BorderRadius.circular(16) : BorderRadius.zero,
            border: isDesktop ? Border.all(color: isDark ? Colors.white10 : Colors.grey.shade200) : null,
          ),
          clipBehavior: isDesktop ? Clip.antiAlias : Clip.none,
          child: isDesktop
              ? Row(
                  children: [
                    SizedBox(width: 340, child: sidebar),
                    VerticalDivider(width: 1, thickness: 1, color: isDark ? Colors.white10 : Colors.grey.shade200),
                    Expanded(
                      child: activeTicket != null
                          ? AdminLiveChatPane(
                              key: ValueKey(activeTicket['id']),
                              ticket: activeTicket,
                              systemTransactions: widget.systemTransactions,
                              allBudgets: widget.allBudgets,
                              isDark: isDark,
                              isAdminView: widget.isAdminView,
                              onRefreshParent: widget.onRefresh,
                              onRequeryTransaction: widget.onRequeryTransaction,
                              onRefundTransaction: widget.onRefundTransaction,
                              onUpdateTxStatus: widget.onUpdateTxStatus,
                              onInspectCustomer: widget.onInspectCustomer,
                              onResolveTicket: () async {
                                await widget.onResolveTicket(activeTicket['id']);
                                await widget.onRefresh();
                              },
                            )
                          : _buildEmptyConversationPlaceholder(isDark),
                    ),
                  ],
                )
              : sidebar,
        );
      },
    );
  }

  Widget _buildChatListSidebar({
    required List<Map<String, dynamic>> filteredTickets,
    required int openCount,
    required int unassignedCount,
    required int reportedCount,
    required int investigatingCount,
    required int waitingCount,
    required int needsAdminCount,
    required int resolvedCount,
    required int closedCount,
    required int totalCount,
    required Map<String, dynamic>? activeTicket,
    required bool isDark,
    bool isMobile = false,
  }) {
    final surfaceBorder = isDark ? Colors.white10 : Colors.grey.shade200;
    final hasCatFilter = _selectedCategoryFilter != 'all';

    return Column(
      children: [
        // Ultra-compact Toolbar (Inline KPI pills + Search/Category + Status Chips)
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 7),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF161D22) : const Color(0xFFF8FAF9),
            border: Border(bottom: BorderSide(color: surfaceBorder)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Row 1: Compact inline KPI strip + refresh button
              Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _kpiPill('New', reportedCount, Colors.orange, () => setState(() => _selectedStatusFilter = 'escalated')),
                          const SizedBox(width: 5),
                          _kpiPill('Active', investigatingCount, const Color(0xFF3B82F6), () => setState(() => _selectedStatusFilter = 'in_progress')),
                          const SizedBox(width: 5),
                          _kpiPill('Admin', needsAdminCount, AppColors.errorRed, () => setState(() => _selectedStatusFilter = 'awaiting_admin')),
                          const SizedBox(width: 5),
                          _kpiPill('Done', resolvedCount, AppColors.successGreen, () => setState(() => _selectedStatusFilter = 'resolved')),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      icon: Icon(LucideIcons.refreshCw, size: 14, color: isDark ? Colors.white70 : AppColors.textGrey),
                      tooltip: 'Refresh Tickets',
                      onPressed: widget.onRefresh,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // Row 2: Search + compact Category Popup Filter side-by-side
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 35,
                      child: TextField(
                        controller: _searchController,
                        onChanged: (val) => setState(() => _searchQuery = val),
                        style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white : AppColors.textDark),
                        decoration: InputDecoration(
                          hintText: 'Search name, phone, ref...',
                          hintStyle: TextStyle(color: isDark ? Colors.white38 : Colors.grey.shade500, fontSize: 12),
                          prefixIcon: const Icon(LucideIcons.search, size: 14),
                          prefixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? GestureDetector(
                                  onTap: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                  child: const Icon(LucideIcons.x, size: 14),
                                )
                              : null,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                          filled: true,
                          fillColor: isDark ? const Color(0xFF0F1519) : Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide(color: surfaceBorder),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide(color: surfaceBorder),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  PopupMenuButton<String>(
                    tooltip: 'Filter by Issue Category',
                    color: isDark ? const Color(0xFF1E262B) : Colors.white,
                    onSelected: (v) => setState(() => _selectedCategoryFilter = v),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'all',
                        child: Row(
                          children: [
                            Icon(LucideIcons.layers, size: 14, color: _selectedCategoryFilter == 'all' ? AppColors.primaryForest : Colors.grey),
                            const SizedBox(width: 8),
                            const Text('All Categories', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                      ...TicketMeta.categories.map((c) => PopupMenuItem(
                            value: c,
                            child: Row(
                              children: [
                                Icon(TicketMeta.categoryIcon(c), size: 14, color: _selectedCategoryFilter == c ? AppColors.primaryForest : Colors.grey),
                                const SizedBox(width: 8),
                                Text(TicketMeta.categoryLabel(c), style: const TextStyle(fontSize: 12.5)),
                              ],
                            ),
                          )),
                    ],
                    child: Container(
                      height: 35,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      decoration: BoxDecoration(
                        color: hasCatFilter
                            ? AppColors.primaryForest.withValues(alpha: isDark ? 0.3 : 0.12)
                            : (isDark ? const Color(0xFF0F1519) : Colors.white),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: hasCatFilter ? AppColors.primaryForest : surfaceBorder,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            hasCatFilter ? TicketMeta.categoryIcon(_selectedCategoryFilter) : LucideIcons.slidersHorizontal,
                            size: 14,
                            color: hasCatFilter ? AppColors.primaryForest : (isDark ? Colors.white70 : AppColors.textDark),
                          ),
                          if (hasCatFilter) ...[
                            const SizedBox(width: 4),
                            Container(width: 6, height: 6, decoration: const BoxDecoration(color: AppColors.primaryForest, shape: BoxShape.circle)),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // Row 3: Slim horizontally scrollable stage filter pills
              SizedBox(
                height: 27,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _buildFilterChip('Open', 'open', openCount, isDark),
                    const SizedBox(width: 4),
                    _buildFilterChip('Unassigned', 'unassigned', unassignedCount, isDark),
                    const SizedBox(width: 4),
                    _buildFilterChip('Reported', 'escalated', reportedCount, isDark),
                    const SizedBox(width: 4),
                    _buildFilterChip('Investigating', 'in_progress', investigatingCount, isDark),
                    const SizedBox(width: 4),
                    _buildFilterChip('Waiting', 'waiting_customer', waitingCount, isDark),
                    const SizedBox(width: 4),
                    _buildFilterChip('Needs Admin', 'awaiting_admin', needsAdminCount, isDark),
                    const SizedBox(width: 4),
                    _buildFilterChip('Resolved', 'resolved', resolvedCount, isDark),
                    const SizedBox(width: 4),
                    _buildFilterChip('Closed', 'closed', closedCount, isDark),
                    const SizedBox(width: 4),
                    _buildFilterChip('All', 'all', totalCount, isDark),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Maximized Conversation List (WhatsApp style)
        Expanded(
          child: widget.isLoadingTickets
              ? const Center(child: CircularProgressIndicator(color: AppColors.primaryForest))
              : filteredTickets.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(LucideIcons.checkCheck, size: 38, color: AppColors.successGreen.withValues(alpha: 0.75)),
                            const SizedBox(height: 10),
                            const Text('No conversations match this filter.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: filteredTickets.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        indent: 66,
                        color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100,
                      ),
                      itemBuilder: (context, index) {
                        final ticket = filteredTickets[index];
                        final isSelected = !isMobile && activeTicket != null && activeTicket['id'] == ticket['id'];
                        final unreadCount = (ticket['unread_user_count'] as num?)?.toInt() ?? 0;
                        final hasUnread = ticket['admin_unread'] == true || unreadCount > 0;
                        final profile = ticket['profiles'] is Map ? Map<String, dynamic>.from(ticket['profiles'] as Map) : null;
                        final name = (profile?['full_name'] ?? profile?['phone'] ?? profile?['email']?.toString().split('@').first ?? 'Customer').toString();
                        final status = (ticket['status'] ?? 'escalated').toString();
                        final category = (ticket['issue_category'] ?? 'general').toString();
                        final priority = (ticket['priority'] ?? 'normal').toString();
                        final stageColor = TicketMeta.stageColor(status);
                        final priorityColor = TicketMeta.priorityColor(priority);
                        final assigneeName = ticket['assignee']?['full_name']?.toString();
                        final dt = DateTime.tryParse((ticket['updated_at'] ?? ticket['created_at'] ?? '').toString())?.toLocal();
                        final timeLabel = dt != null
                            ? (DateUtils.isSameDay(dt, DateTime.now()) ? DateFormat('HH:mm').format(dt) : DateFormat('MMM d').format(dt))
                            : '';

                        return InkWell(
                          onTap: () {
                            if (hasUnread) {
                              setState(() {
                                ticket['admin_unread'] = false;
                                ticket['unread_user_count'] = 0;
                              });
                            }
                            if (isMobile) {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => Scaffold(
                                    body: SafeArea(
                                      child: AdminLiveChatPane(
                                        ticket: ticket,
                                        systemTransactions: widget.systemTransactions,
                                        allBudgets: widget.allBudgets,
                                        isDark: isDark,
                                        isAdminView: widget.isAdminView,
                                        showBackButton: true,
                                        onRefreshParent: widget.onRefresh,
                                        onRequeryTransaction: widget.onRequeryTransaction,
                                        onRefundTransaction: widget.onRefundTransaction,
                                        onUpdateTxStatus: widget.onUpdateTxStatus,
                                        onInspectCustomer: widget.onInspectCustomer,
                                        onResolveTicket: () async {
                                          await widget.onResolveTicket(ticket['id']);
                                          await widget.onRefresh();
                                          if (context.mounted) Navigator.pop(context);
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ).then((_) => widget.onRefresh());
                            } else {
                              setState(() => _activeTicket = ticket);
                            }
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? (isDark ? AppColors.primaryForest.withValues(alpha: 0.28) : const Color(0xFFDFF2E6))
                                  : (hasUnread
                                      ? (isDark ? const Color(0xFF132A20) : const Color(0xFFEDF9F1))
                                      : Colors.transparent),
                              border: Border(
                                left: BorderSide(
                                  color: hasUnread
                                      ? AppColors.successGreen
                                      : (isSelected ? AppColors.primaryForest : Colors.transparent),
                                  width: hasUnread || isSelected ? 3.5 : 0,
                                ),
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                            child: Row(
                              children: [
                                // WhatsApp client avatar + category badge corner
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    _buildClientAvatar(
                                      profile: profile,
                                      name: name,
                                      radius: 22,
                                      fallbackBg: isDark ? const Color(0xFF1E3A2F) : AppColors.primaryForest,
                                    ),
                                    Positioned(
                                      right: -2,
                                      bottom: -2,
                                      child: Container(
                                        width: 17,
                                        height: 17,
                                        decoration: BoxDecoration(
                                          color: stageColor,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: isDark ? const Color(0xFF11181C) : Colors.white,
                                            width: 1.8,
                                          ),
                                        ),
                                        child: Icon(TicketMeta.categoryIcon(category), size: 9, color: Colors.white),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              name,
                                              style: TextStyle(
                                                fontWeight: hasUnread ? FontWeight.w900 : FontWeight.w700,
                                                fontSize: 13.8,
                                                color: isDark ? Colors.white : AppColors.textDark,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            timeLabel,
                                            style: TextStyle(
                                              fontSize: 10.2,
                                              fontWeight: hasUnread ? FontWeight.w800 : FontWeight.w500,
                                              color: hasUnread ? AppColors.successGreen : AppColors.textGrey,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${ticket['title'] ?? 'Support Inquiry'}',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: hasUnread ? FontWeight.w700 : FontWeight.normal,
                                                color: hasUnread
                                                    ? (isDark ? Colors.white : AppColors.textDark)
                                                    : (isDark ? Colors.white70 : AppColors.textDark.withValues(alpha: 0.72)),
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                              maxLines: 1,
                                            ),
                                          ),
                                          if (hasUnread)
                                            Container(
                                              margin: const EdgeInsets.only(left: 6),
                                              padding: EdgeInsets.symmetric(horizontal: unreadCount > 0 ? 6.5 : 6, vertical: 2),
                                              constraints: const BoxConstraints(minWidth: 20),
                                              decoration: BoxDecoration(
                                                color: AppColors.successGreen,
                                                borderRadius: BorderRadius.circular(99),
                                              ),
                                              child: Text(
                                                unreadCount > 0 ? (unreadCount > 99 ? '99+' : '$unreadCount') : 'NEW',
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 4,
                                        runSpacing: 3,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          _miniBadge(TicketMeta.stageStaffLabel(status).toUpperCase(), stageColor),
                                          if (priority == 'high' || priority == 'urgent')
                                            _miniBadge(priority.toUpperCase(), priorityColor),
                                          if (TicketMeta.isOpen(status))
                                            _slaBadge(ticket['created_at']?.toString()),
                                          Text(
                                            assigneeName != null && assigneeName.isNotEmpty
                                                ? '• $assigneeName'
                                                : (ticket['id'] ?? '').toString(),
                                            style: const TextStyle(fontSize: 9.2, color: AppColors.textGrey, fontFamily: 'monospace'),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _kpiPill(String label, int count, Color color, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(99),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 4),
            Text(
              '$label $count',
              style: TextStyle(fontSize: 10.2, fontWeight: FontWeight.w800, color: color),
            ),
          ],
        ),
      ),
    );
  }

  Widget _slaBadge(String? createdAtRaw) {
    final dt = createdAtRaw != null ? DateTime.tryParse(createdAtRaw) : null;
    if (dt == null) return const SizedBox.shrink();
    final mins = DateTime.now().difference(dt.toLocal()).inMinutes;
    final String label = mins < 60
        ? '${mins.clamp(1, 59)}m'
        : (mins < 1440 ? '${mins ~/ 60}h' : '${mins ~/ 1440}d+');
    final Color color = mins < 60
        ? AppColors.successGreen
        : (mins < 240 ? Colors.orange : AppColors.errorRed);
    return _miniBadge('WAIT $label', color);
  }

  Widget _miniBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 8.3, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _buildEmptyConversationPlaceholder(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: (isDark ? const Color(0xFF949DAA) : AppColors.primaryForest).withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              LucideIcons.messageSquare,
              size: 48,
              color: isDark ? const Color(0xFF949DAA) : AppColors.primaryForest,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Select a conversation',
            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold, color: isDark ? Colors.white : AppColors.textDark),
          ),
          const SizedBox(height: 6),
          const Text(
            'Classify, advance stages, log notes, and reply live like WhatsApp.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textGrey, fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, String value, int count, bool isDark) {
    final isSelected = _selectedStatusFilter == value;
    return InkWell(
      borderRadius: BorderRadius.circular(99),
      onTap: () => setState(() => _selectedStatusFilter = value),
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primaryForest
              : (isDark ? const Color(0xFF0F1519) : Colors.grey.shade200),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          '$label ($count)',
          style: TextStyle(
            color: isSelected ? Colors.white : (isDark ? const Color(0xFFD1D5DB) : AppColors.textDark),
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            fontSize: 10.2,
          ),
        ),
      ),
    );
  }
}

/// Mobile-safe, WhatsApp-style Live Chat & Stage Workflow Pane
class AdminLiveChatPane extends StatefulWidget {
  final Map<String, dynamic> ticket;
  final List<Map<String, dynamic>> systemTransactions;
  final List<Map<String, dynamic>> allBudgets;
  final bool isDark;
  final bool isAdminView;
  final bool showBackButton;
  final Future<void> Function() onResolveTicket;
  final Future<void> Function()? onRefreshParent;
  final Future<Map<String, dynamic>?> Function(String vendorRef)? onRequeryTransaction;
  final Future<void> Function(Map<String, dynamic> tx)? onRefundTransaction;
  final Future<void> Function(String txId, String newStatus)? onUpdateTxStatus;
  final void Function(String profileId)? onInspectCustomer;

  const AdminLiveChatPane({
    super.key,
    required this.ticket,
    this.systemTransactions = const [],
    this.allBudgets = const [],
    required this.isDark,
    this.isAdminView = false,
    this.showBackButton = false,
    required this.onResolveTicket,
    this.onRefreshParent,
    this.onRequeryTransaction,
    this.onRefundTransaction,
    this.onUpdateTxStatus,
    this.onInspectCustomer,
  });

  @override
  State<AdminLiveChatPane> createState() => _AdminLiveChatPaneState();
}

class _AdminLiveChatPaneState extends State<AdminLiveChatPane> {
  final TextEditingController _msgController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<Map<String, dynamic>> _messages = [];
  StreamSubscription? _chatSubscription;
  bool _isLoading = true;
  bool _isRequerying = false;
  bool _isUpdatingMeta = false;
  Map<String, dynamic>? _linkedTx;
  late Map<String, dynamic> _ticket;

  @override
  void initState() {
    super.initState();
    _ticket = Map<String, dynamic>.from(widget.ticket);
    _resolveLinkedTransaction();
    _loadMessagesAndSubscribe();
  }

  @override
  void didUpdateWidget(covariant AdminLiveChatPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ticket != oldWidget.ticket) {
      _ticket = Map<String, dynamic>.from(widget.ticket);
    }
    if (oldWidget.systemTransactions != widget.systemTransactions ||
        oldWidget.ticket['transaction_id'] != widget.ticket['transaction_id']) {
      _resolveLinkedTransaction();
    }
  }

  Future<void> _resolveLinkedTransaction() async {
    final txId = _ticket['transaction_id']?.toString();
    if (txId == null || txId.isEmpty) {
      if (mounted && _linkedTx != null) setState(() => _linkedTx = null);
      return;
    }
    for (final tx in widget.systemTransactions) {
      if (tx['id']?.toString() == txId) {
        if (mounted) setState(() => _linkedTx = tx);
        return;
      }
    }
    try {
      final fetched = await SupabaseService.client
          .from('transactions')
          .select('*, profiles(full_name, phone, email)')
          .eq('id', txId)
          .maybeSingle();
      if (mounted && fetched != null) {
        setState(() => _linkedTx = Map<String, dynamic>.from(fetched));
      }
    } catch (e) {
      debugPrint('Failed to load linked ticket tx: $e');
    }
  }

  Future<void> _claimTicket() async {
    setState(() => _isUpdatingMeta = true);
    try {
      final res = await SupabaseService.client.rpc('support_claim_ticket', params: {
        'p_ticket_id': _ticket['id'].toString(),
      });
      await widget.onRefreshParent?.call();
      if (mounted) {
        final newStatus = res is Map ? res['status']?.toString() : null;
        if (newStatus != null) setState(() => _ticket['status'] = newStatus);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ticket claimed! Stage moved to Investigating.'), backgroundColor: AppColors.primaryForest),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to claim ticket: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _isUpdatingMeta = false);
    }
  }

  Future<void> _updateTicketField({
    String? status,
    String? category,
    String? priority,
    String? note,
    bool isInternal = false,
  }) async {
    setState(() => _isUpdatingMeta = true);
    try {
      await SupabaseService.client.rpc('support_update_ticket', params: {
        'p_ticket_id': _ticket['id'].toString(),
        'p_status': status,
        'p_priority': priority,
        'p_issue_category': category,
        'p_resolution_note': note,
        'p_is_internal': isInternal,
      });
      setState(() {
        if (status != null) _ticket['status'] = status;
        if (category != null) _ticket['issue_category'] = category;
        if (priority != null) _ticket['priority'] = priority;
        if (note != null && note.isNotEmpty) _ticket['resolution_note'] = note;
      });
      await widget.onRefreshParent?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ticket updated & logged to timeline!'), duration: Duration(seconds: 2), backgroundColor: AppColors.successGreen),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Update failed: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _isUpdatingMeta = false);
    }
  }

  Future<void> _addTimelineNote(String note, bool isInternal) async {
    try {
      await SupabaseService.client.rpc('support_add_ticket_event', params: {
        'p_ticket_id': _ticket['id'].toString(),
        'p_summary': note,
        'p_event_type': 'note',
        'p_is_internal': isInternal,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isInternal ? 'Internal staff note recorded.' : 'Public progress update shared with client.'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to log note: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    }
  }

  Future<void> _promptStageChangeWithNote(String newStage) async {
    final noteCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Move to "${TicketMeta.stageStaffLabel(newStage)}"'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Add a brief status note so both the client and Admin can track what was done:', style: TextStyle(fontSize: 12.5)),
            const SizedBox(height: 10),
            TextField(
              controller: noteCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Progress / Resolution Note (optional)',
                hintText: 'e.g. Checked provider log, waiting for bank reversal confirmation',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: TicketMeta.stageColor(newStage), foregroundColor: Colors.white),
            child: const Text('Update Stage'),
          ),
        ],
      ),
    );
    final note = noteCtrl.text.trim();
    noteCtrl.dispose();
    if (ok == true) {
      await _updateTicketField(status: newStage, note: note.isNotEmpty ? note : null);
    }
  }

  Future<void> _promptEscalateToAdmin() async {
    String actionType = 'refund_tx';
    final amountCtrl = TextEditingController(
      text: _linkedTx != null ? ((_linkedTx!['amount'] as num?)?.toDouble() ?? 0).abs().toStringAsFixed(2) : '',
    );
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Escalate to Super Admin'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: actionType,
                decoration: const InputDecoration(labelText: 'Requested Admin Action'),
                items: const [
                  DropdownMenuItem(value: 'refund_tx', child: Text('Refund Failed Transaction')),
                  DropdownMenuItem(value: 'release_budget_waive_fee', child: Text('Release Budget & Waive Fee')),
                  DropdownMenuItem(value: 'manual_credit_review', child: Text('Manual Credit / Deposit Review')),
                  DropdownMenuItem(value: 'unfreeze_account', child: Text('Unfreeze / Review Account')),
                ],
                onChanged: (v) => setDlg(() => actionType = v ?? 'refund_tx'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Amount (₦, optional)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: reasonCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Verification Summary',
                  hintText: 'Include provider requery result, customer proof, or notes',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.errorRed, foregroundColor: Colors.white),
              child: const Text('Escalate'),
            ),
          ],
        ),
      ),
    );
    final amt = double.tryParse(amountCtrl.text.trim());
    final reason = reasonCtrl.text.trim();
    amountCtrl.dispose();
    reasonCtrl.dispose();
    if (ok != true || reason.isEmpty) return;

    setState(() => _isUpdatingMeta = true);
    try {
      final res = await SupabaseService.client.rpc('support_request_admin_action', params: {
        'p_ticket_id': _ticket['id'].toString(),
        'p_action_type': actionType,
        'p_tx_id': _linkedTx?['id']?.toString(),
        'p_amount': amt,
        'p_reason': reason,
      });
      if (mounted && res is Map) {
        setState(() {
          _ticket['status'] = 'awaiting_admin';
          _ticket['priority'] = 'high';
          _ticket['escalation_request'] = res['escalation_request'];
        });
      }
      await widget.onRefreshParent?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ticket escalated to Super Admin!'), backgroundColor: AppColors.primaryForest),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Escalation failed: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _isUpdatingMeta = false);
    }
  }

  Future<void> _promptAdminEscalationDecision(String decision) async {
    final noteCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(decision == 'approved' ? 'Approve Escalation Request' : 'Decline Escalation Request'),
        content: TextField(
          controller: noteCtrl,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Decision Note (visible to Customer & Agent)',
            hintText: 'e.g. Refund verified and executed / Insufficient evidence',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: decision == 'approved' ? AppColors.successGreen : AppColors.errorRed,
              foregroundColor: Colors.white,
            ),
            child: Text(decision == 'approved' ? 'Approve' : 'Decline'),
          ),
        ],
      ),
    );
    final note = noteCtrl.text.trim();
    noteCtrl.dispose();
    if (ok != true) return;

    setState(() => _isUpdatingMeta = true);
    try {
      final res = await SupabaseService.client.rpc('admin_resolve_escalation', params: {
        'p_ticket_id': _ticket['id'].toString(),
        'p_decision': decision,
        'p_note': note,
      });
      if (mounted && res is Map) {
        setState(() {
          _ticket['status'] = res['status'] ?? _ticket['status'];
          _ticket['escalation_request'] = res['escalation_request'];
        });
      }
      await widget.onRefreshParent?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Escalation $decision and logged!'), backgroundColor: AppColors.primaryForest),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Decision failed: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _isUpdatingMeta = false);
    }
  }

  Future<void> _runRequery(Map<String, dynamic> tx) async {
    final vendorRef = (tx['vendor_reference'] ?? '').toString().trim();
    if (vendorRef.isEmpty || widget.onRequeryTransaction == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No vendor reference available to requery for this transaction.'), backgroundColor: AppColors.errorRed),
        );
      }
      return;
    }
    setState(() => _isRequerying = true);
    try {
      final res = await widget.onRequeryTransaction!(vendorRef);
      final st = (res?['status'] ?? 'checked').toString().toUpperCase();
      final remark = (res?['remark'] ?? '').toString();
      try {
        await SupabaseService.client.rpc('support_add_ticket_event', params: {
          'p_ticket_id': _ticket['id'].toString(),
          'p_summary': remark.isNotEmpty
              ? 'Provider requery for $vendorRef → $st ($remark)'
              : 'Provider requery for $vendorRef → $st',
          'p_event_type': 'requery',
          'p_is_internal': false,
          'p_details': {'vendor_reference': vendorRef, 'status': st},
        });
      } catch (_) {}

      await widget.onRefreshParent?.call();
      await _resolveLinkedTransaction();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(remark.isNotEmpty ? 'Requery: $st — $remark' : 'Requery completed: $st'),
            backgroundColor: st == 'SUCCESS' ? AppColors.successGreen : AppColors.primaryForest,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isRequerying = false);
    }
  }

  String _formatDateTime(dynamic raw) {
    final dt = raw != null ? DateTime.tryParse(raw.toString()) : null;
    if (dt == null) return 'N/A';
    return DateFormat('MMM dd, yyyy • hh:mm a').format(dt.toLocal());
  }

  void _showLinkedTransactionModal(Map<String, dynamic> tx) {
    final isDark = widget.isDark;
    final surface = isDark ? const Color(0xFF161920) : Colors.white;
    final border = isDark ? const Color(0xFF262B36) : Colors.grey.shade200;
    final titleColor = isDark ? const Color(0xFFE6EAF0) : AppColors.textDark;
    final muted = isDark ? const Color(0xFF949DAA) : AppColors.textGrey;
    final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;
    final isCredit = amt > 0;
    final status = (tx['status'] ?? 'pending').toString().toLowerCase();
    final category = (tx['category'] ?? '').toString().toLowerCase();
    final vendorRef = (tx['vendor_reference'] ?? '').toString().trim();
    final txRef = (tx['reference'] ?? '').toString().trim();
    final isBudget = category == 'budget';
    final isRefundTx = txRef.startsWith('REFUND-');
    final isRefunded = (tx['subtitle'] ?? '').toString().toLowerCase().contains('(refunded') ||
        (txRef.isNotEmpty &&
            widget.systemTransactions.any((other) =>
                (other['reference'] ?? '').toString().startsWith('REFUND-') &&
                (other['vendor_reference'] ?? '').toString().trim() == txRef));
    final canRefund = !isBudget && !isCredit && !isRefundTx && !isRefunded && status != 'cancelled';
    final statusColor = isRefunded
        ? Colors.blue
        : (status == 'success'
            ? AppColors.successGreen
            : (status == 'pending' ? Colors.orange : (status == 'locked' ? Colors.blue : AppColors.errorRed)));

    Map<String, dynamic>? linkedBudget;
    if (isBudget && vendorRef.isNotEmpty) {
      for (final b in widget.allBudgets) {
        if (b['id']?.toString() == vendorRef) {
          linkedBudget = b;
          break;
        }
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: border)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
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
                          Text(tx['title']?.toString() ?? 'Transaction Details',
                              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: titleColor)),
                          Text('Ref: ${tx['reference'] ?? 'N/A'}', style: TextStyle(fontSize: 11.5, color: muted)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(6)),
                      child: Text(
                        isRefunded ? 'REFUNDED' : (canRefund && status == 'failed' ? 'FAILED • REFUND' : status.toUpperCase()),
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: statusColor),
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: Icon(LucideIcons.x, size: 18, color: muted)),
                  ],
                ),
                const Divider(height: 18),
                _txRow('Customer', tx['profiles']?['full_name']?.toString() ?? 'N/A', titleColor, muted),
                _txRow('Phone', tx['profiles']?['phone']?.toString() ?? 'N/A', titleColor, muted),
                _txRow('Amount', '${isCredit ? '+' : '-'}${CurrencyFormatter.format(amt.abs())}', isCredit ? AppColors.successGreen : Colors.redAccent, muted, bold: true),
                _txRow('Category', category.toUpperCase(), titleColor, muted),
                _txRow('Provider', tx['provider']?.toString() ?? 'N/A', titleColor, muted),
                _txRow('Vendor Ref', vendorRef.isNotEmpty ? vendorRef : 'None returned', titleColor, muted),
                _txRow('Created At', _formatDateTime(tx['created_at']), titleColor, muted),
                if (linkedBudget != null) ...[
                  _txRow('Scheduled Run', linkedBudget['next_run_date'] != null ? _formatDateTime(linkedBudget['next_run_date']) : 'Manual Reservation', const Color(0xFF60A5FA), muted, bold: true),
                  _txRow('Frequency', (linkedBudget['frequency'] ?? 'one_time').toString().replaceAll('_', ' ').toUpperCase(), titleColor, muted),
                ],
                const SizedBox(height: 6),
                Text('Provider Message', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: muted)),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0F1115) : const Color(0xFFF6F7F9),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: border),
                  ),
                  child: SelectableText(tx['subtitle']?.toString() ?? 'No details recorded.', style: TextStyle(fontSize: 12, color: titleColor, height: 1.4)),
                ),
                const Divider(height: 22),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    if (!isBudget && status != 'success' && vendorRef.isNotEmpty && widget.onRequeryTransaction != null)
                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _runRequery(tx);
                        },
                        icon: const Icon(LucideIcons.refreshCw, size: 14),
                        label: const Text('Requery'),
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
                      ),
                    if (canRefund && widget.onRefundTransaction != null)
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          widget.onRefundTransaction!(tx);
                        },
                        icon: const Icon(LucideIcons.undo, size: 14, color: AppColors.errorRed),
                        label: Text(widget.isAdminView ? 'Issue Refund' : 'Escalate Refund', style: const TextStyle(color: AppColors.errorRed)),
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: AppColors.errorRed)),
                      ),
                    if (!isBudget && status == 'pending' && widget.onUpdateTxStatus != null)
                      OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await widget.onUpdateTxStatus!(tx['id'].toString(), 'success');
                          await _resolveLinkedTransaction();
                        },
                        icon: const Icon(LucideIcons.checkCircle, size: 14, color: AppColors.successGreen),
                        label: const Text('Mark Success', style: TextStyle(color: AppColors.successGreen)),
                      ),
                    TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Close', style: TextStyle(color: muted))),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _txRow(String label, String value, Color valueColor, Color muted, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 105, child: Text(label, style: TextStyle(fontSize: 11.5, color: muted))),
          Expanded(
            child: SelectableText(value, style: TextStyle(fontSize: 12, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: valueColor)),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _chatSubscription?.cancel();
    _msgController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadMessagesAndSubscribe() async {
    final ticketId = _ticket['id'];
    try {
      await SupabaseService.client
          .from('support_tickets')
          .update({'admin_unread': false, 'unread_user_count': 0})
          .eq('id', ticketId);
      _ticket['admin_unread'] = false;
      _ticket['unread_user_count'] = 0;
      final res = await SupabaseService.client
          .from('support_messages')
          .select()
          .eq('ticket_id', ticketId)
          .order('created_at', ascending: true);

      if (mounted) {
        setState(() {
          _messages
            ..clear()
            ..addAll(List<Map<String, dynamic>>.from(res));
          _isLoading = false;
        });
        _scrollToBottom();
      }

      _chatSubscription = SupabaseService.client
          .from('support_messages')
          .stream(primaryKey: ['id'])
          .eq('ticket_id', ticketId)
          .listen((data) {
            if (data.isNotEmpty && mounted) {
              setState(() {
                for (final row in data) {
                  final msgId = row['id'];
                  if (!_messages.any((m) => m['id'] == msgId)) _messages.add(row);
                }
                _messages.sort((a, b) => (a['created_at'] ?? '').toString().compareTo((b['created_at'] ?? '').toString()));
              });
              _scrollToBottom();
            }
          });
    } catch (e) {
      debugPrint('Failed to load admin chat pane: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage() async {
    final text = _msgController.text.trim();
    if (text.isEmpty) return;
    _msgController.clear();
    final ticketId = _ticket['id'];
    final uid = SupabaseService.client.auth.currentUser?.id;
    try {
      await SupabaseService.client.from('support_messages').insert({
        'ticket_id': ticketId,
        'sender_id': uid,
        'message': text,
        'is_admin': true,
      });
      await SupabaseService.client.from('support_tickets').update({'user_unread': true, 'admin_unread': false}).eq('id', ticketId);
    } catch (e) {
      debugPrint('Failed to send admin support message: $e');
    }
  }

  String _dayHeaderLabel(DateTime dt) {
    final now = DateTime.now();
    if (DateUtils.isSameDay(dt, now)) return 'TODAY';
    if (DateUtils.isSameDay(dt, now.subtract(const Duration(days: 1)))) return 'YESTERDAY';
    return DateFormat('MMM d, yyyy').format(dt).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final profile = _ticket['profiles'] is Map ? Map<String, dynamic>.from(_ticket['profiles'] as Map) : null;
    final name = (profile?['full_name'] ?? profile?['phone'] ?? profile?['email']?.toString().split('@').first ?? 'Customer').toString();
    final contact = (profile?['phone']?.toString().isNotEmpty == true)
        ? profile!['phone'].toString()
        : (profile?['email'] ?? '').toString();
    final status = (_ticket['status'] ?? 'escalated').toString();
    final category = (_ticket['issue_category'] ?? 'general').toString();
    final priority = (_ticket['priority'] ?? 'normal').toString();
    final stageColor = TicketMeta.stageColor(status);
    final assigneeName = _ticket['assignee']?['full_name']?.toString();
    final rawEscalation = _ticket['escalation_request'];
    final escalation = rawEscalation is Map ? Map<String, dynamic>.from(rawEscalation) : null;
    final pendingAdminDecision = escalation != null && escalation['status'] == 'pending_admin';
    final linkedTxStatus = (_linkedTx?['status'] ?? '').toString().toLowerCase();
    final canQuickRequery = _linkedTx != null &&
        linkedTxStatus != 'success' &&
        (_linkedTx!['vendor_reference'] ?? '').toString().trim().isNotEmpty &&
        (_linkedTx!['category'] ?? '').toString().toLowerCase() != 'budget' &&
        widget.onRequeryTransaction != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 520;

        return Column(
          children: [
            // WhatsApp-Style Chat Header
            Container(
              padding: EdgeInsets.symmetric(horizontal: isCompact ? 6 : 14, vertical: 8),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1F2C33) : AppColors.primaryForest,
                border: Border(bottom: BorderSide(color: isDark ? Colors.white10 : Colors.black12)),
              ),
              child: Row(
                children: [
                  if (widget.showBackButton)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(LucideIcons.arrowLeft, color: Colors.white, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  _buildClientAvatar(
                    profile: profile,
                    name: name,
                    radius: 18,
                    fallbackBg: isDark ? AppColors.primaryForest : AppColors.accentLime,
                    fallbackFg: isDark ? Colors.white : AppColors.textDark,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: Colors.white),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${_ticket['id']} • $contact',
                          style: const TextStyle(fontSize: 10.5, color: Colors.white70),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (widget.onInspectCustomer != null && (_ticket['profile_id'] ?? '').toString().isNotEmpty)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Customer Care Drawer',
                      icon: const Icon(LucideIcons.userCog, size: 18, color: Colors.white),
                      onPressed: () => widget.onInspectCustomer!(_ticket['profile_id'].toString()),
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Resolution Timeline',
                    icon: const Icon(LucideIcons.history, size: 18, color: Colors.white),
                    onPressed: () => showTicketTimelineSheet(
                      context,
                      ticketId: _ticket['id'].toString(),
                      ticketSnapshot: _ticket,
                      isStaffView: true,
                      onAddNote: _addTimelineNote,
                    ),
                  ),
                  if (!isCompact && (assigneeName == null || assigneeName.isEmpty))
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: OutlinedButton.icon(
                        onPressed: _isUpdatingMeta ? null : _claimTicket,
                        icon: const Icon(LucideIcons.userCheck, size: 13, color: Colors.white),
                        label: const Text('Claim', style: TextStyle(fontSize: 11, color: Colors.white)),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Colors.white38),
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          minimumSize: const Size(0, 29),
                        ),
                      ),
                    ),
                  if (TicketMeta.isOpen(status))
                    isCompact
                        ? IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Mark Resolved',
                            icon: const Icon(LucideIcons.checkCircle2, size: 20, color: AppColors.accentLime),
                            onPressed: _isUpdatingMeta ? null : () => _promptStageChangeWithNote('resolved'),
                          )
                        : ElevatedButton.icon(
                            onPressed: _isUpdatingMeta ? null : () => _promptStageChangeWithNote('resolved'),
                            icon: const Icon(LucideIcons.checkCircle, size: 13),
                            label: const Text('Resolve', style: TextStyle(fontSize: 11.5)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.accentLime,
                              foregroundColor: AppColors.textDark,
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                              minimumSize: const Size(0, 29),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                ],
              ),
            ),

            // Ultra-compact Single-Row Classification Strip + Slim Stepper
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 5),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF161D22) : Colors.white,
                border: Border(bottom: BorderSide(color: isDark ? Colors.white10 : Colors.grey.shade200)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _metaDropdown(
                          value: status,
                          color: stageColor,
                          isDark: isDark,
                          items: TicketMeta.stages
                              .map((s) => DropdownMenuItem(value: s, child: Text(TicketMeta.stageStaffLabel(s))))
                              .toList(),
                          onChanged: (v) {
                            if (v != null && v != status) _promptStageChangeWithNote(v);
                          },
                        ),
                        const SizedBox(width: 6),
                        _metaDropdown(
                          value: category,
                          color: AppColors.primaryForest,
                          isDark: isDark,
                          items: TicketMeta.categories
                              .map((c) => DropdownMenuItem(value: c, child: Text(TicketMeta.categoryLabel(c))))
                              .toList(),
                          onChanged: (v) {
                            if (v != null && v != category) _updateTicketField(category: v);
                          },
                        ),
                        const SizedBox(width: 6),
                        _metaDropdown(
                          value: priority,
                          color: TicketMeta.priorityColor(priority),
                          isDark: isDark,
                          items: TicketMeta.priorities
                              .map((pr) => DropdownMenuItem(value: pr, child: Text(pr.toUpperCase())))
                              .toList(),
                          onChanged: (v) {
                            if (v != null && v != priority) _updateTicketField(priority: v);
                          },
                        ),
                        if (isCompact && (assigneeName == null || assigneeName.isEmpty)) ...[
                          const SizedBox(width: 6),
                          _actionPill(
                            icon: LucideIcons.userCheck,
                            label: 'Claim',
                            color: AppColors.primaryForest,
                            onTap: _isUpdatingMeta ? null : _claimTicket,
                          ),
                        ],
                        const SizedBox(width: 6),
                        _actionPill(
                          icon: LucideIcons.plusCircle,
                          label: 'Note',
                          color: isDark ? Colors.white70 : AppColors.primaryForest,
                          onTap: () => showTicketTimelineSheet(
                            context,
                            ticketId: _ticket['id'].toString(),
                            ticketSnapshot: _ticket,
                            isStaffView: true,
                            onAddNote: _addTimelineNote,
                          ),
                        ),
                        if (!widget.isAdminView && TicketMeta.isOpen(status) && !pendingAdminDecision) ...[
                          const SizedBox(width: 6),
                          _actionPill(
                            icon: LucideIcons.shieldAlert,
                            label: 'Escalate',
                            color: AppColors.errorRed,
                            onTap: _isUpdatingMeta ? null : _promptEscalateToAdmin,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 5),
                  TicketStageProgressBar(status: status, isDark: isDark, useStaffLabels: true),
                ],
              ),
            ),

            // Maker-Checker Escalation Approval Banner
            if (pendingAdminDecision)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                color: AppColors.errorRed.withValues(alpha: isDark ? 0.16 : 0.08),
                child: Row(
                  children: [
                    const Icon(LucideIcons.shieldAlert, size: 15, color: AppColors.errorRed),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Admin Approval: ${(escalation['action_type'] ?? '').toString().replaceAll('_', ' ').toUpperCase()}'
                        '${escalation['amount'] != null ? ' (₦${escalation['amount']})' : ''} — ${escalation['reason'] ?? ''}',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: isDark ? Colors.white : AppColors.textDark),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (widget.isAdminView) ...[
                      TextButton(
                        onPressed: _isUpdatingMeta ? null : () => _promptAdminEscalationDecision('declined'),
                        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6), minimumSize: const Size(0, 26)),
                        child: const Text('Decline', style: TextStyle(color: AppColors.errorRed, fontWeight: FontWeight.bold, fontSize: 11)),
                      ),
                      ElevatedButton(
                        onPressed: _isUpdatingMeta ? null : () => _promptAdminEscalationDecision('approved'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.successGreen,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                        ),
                        child: const Text('Approve', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ],
                ),
              ),

            // Compact Linked Issue / Requery Strip (only offers Requery when tx is NOT success!)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: isDark ? const Color(0xFF1A2226) : const Color(0xFFFFF8E6),
              child: Row(
                children: [
                  const Icon(LucideIcons.alertCircle, size: 14, color: Colors.orange),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${_ticket['title']}',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: isDark ? Colors.white70 : AppColors.textDark),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (canQuickRequery) ...[
                    const SizedBox(width: 6),
                    _actionPill(
                      icon: LucideIcons.refreshCw,
                      label: _isRequerying ? '...' : 'Requery',
                      color: Colors.orange.shade800,
                      onTap: _isRequerying ? null : () => _runRequery(_linkedTx!),
                    ),
                  ],
                  if (_linkedTx != null) ...[
                    const SizedBox(width: 6),
                    _actionPill(
                      icon: LucideIcons.receipt,
                      label: 'Txn',
                      color: AppColors.primaryForest,
                      onTap: () => _showLinkedTransactionModal(_linkedTx!),
                    ),
                  ],
                ],
              ),
            ),

            // WhatsApp Chat Canvas
            Expanded(
              child: Container(
                color: isDark ? const Color(0xFF0B141A) : const Color(0xFFEFEAE2),
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator(color: AppColors.primaryForest))
                    : ListView(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
                        children: [
                          // Centered WhatsApp-style System Issue Summary Card
                          Center(
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 460),
                              margin: const EdgeInsets.only(bottom: 14),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF182229) : const Color(0xFFFFF4D6),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isDark ? Colors.white10 : Colors.orange.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    '${_ticket['id']} • ${TicketMeta.categoryLabel(category).toUpperCase()}',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: isDark ? AppColors.accentLime : Colors.orange.shade900,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    (_ticket['description'] ?? _ticket['title'] ?? '').toString(),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.38,
                                      color: isDark ? Colors.white70 : const Color(0xFF4B3D1A),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_messages.isEmpty)
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 16),
                                child: Text(
                                  'No replies yet — tap a quick macro below or type a message to start.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 11.5, color: isDark ? Colors.white54 : Colors.black54),
                                ),
                              ),
                            )
                          else
                            ..._buildMessageItems(profile, name, isDark),
                        ],
                      ),
              ),
            ),

            // One-Tap Quick-Reply Macro Strip
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(8, 5, 8, 4),
              color: isDark ? const Color(0xFF1A2227) : const Color(0xFFF3F6F4),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(right: 5),
                      child: Icon(LucideIcons.zap, size: 13, color: AppColors.primaryForest),
                    ),
                    ...SupportMacros.all.map((macro) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(99),
                          onTap: () {
                            final filled = macro.render(
                              name: name,
                              ticketId: _ticket['id'].toString(),
                              reference: _linkedTx?['reference']?.toString(),
                            );
                            setState(() {
                              _msgController.text = filled;
                              _msgController.selection = TextSelection.collapsed(offset: filled.length);
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF232E35) : Colors.white,
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: isDark ? Colors.white12 : Colors.grey.shade300),
                            ),
                            child: Text(
                              macro.label,
                              style: TextStyle(fontSize: 10.2, fontWeight: FontWeight.w600, color: isDark ? Colors.white70 : AppColors.textDark),
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),

            // WhatsApp Message Composer Bar
            Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
              color: isDark ? const Color(0xFF1F2C33) : const Color(0xFFF0F2F5),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _msgController,
                      onSubmitted: (_) => _sendMessage(),
                      minLines: 1,
                      maxLines: 4,
                      style: TextStyle(fontSize: 13.5, color: isDark ? Colors.white : AppColors.textDark),
                      decoration: InputDecoration(
                        hintText: 'Message $name...',
                        hintStyle: TextStyle(color: isDark ? Colors.white38 : Colors.grey.shade500, fontSize: 13),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                        filled: true,
                        fillColor: isDark ? const Color(0xFF2A3942) : Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _sendMessage,
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: const BoxDecoration(color: AppColors.primaryForest, shape: BoxShape.circle),
                      child: const Icon(LucideIcons.sendHorizontal, color: Colors.white, size: 18),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _buildMessageItems(Map<String, dynamic>? profile, String name, bool isDark) {
    final widgets = <Widget>[];
    DateTime? prevDay;

    for (final m in _messages) {
      final isAdmin = m['is_admin'] as bool? ?? false;
      final text = (m['message'] ?? '').toString();
      final dt = m['created_at'] != null ? DateTime.tryParse(m['created_at'].toString())?.toLocal() : null;
      final timeStr = dt != null ? DateFormat('hh:mm a').format(dt) : '';

      if (dt != null && (prevDay == null || !DateUtils.isSameDay(dt, prevDay))) {
        prevDay = dt;
        widgets.add(
          Center(
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF182229) : const Color(0xFFE1F2EA),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _dayHeaderLabel(dt),
                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: isDark ? Colors.white70 : AppColors.primaryForest),
              ),
            ),
          ),
        );
      }

      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Row(
            mainAxisAlignment: isAdmin ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!isAdmin) ...[
                _buildClientAvatar(profile: profile, name: name, radius: 13),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 460),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isAdmin
                        ? (isDark ? const Color(0xFF005C4B) : const Color(0xFFD9FDD3))
                        : (isDark ? const Color(0xFF202C33) : Colors.white),
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(14),
                      topRight: const Radius.circular(14),
                      bottomLeft: Radius.circular(isAdmin ? 14 : 3),
                      bottomRight: Radius.circular(isAdmin ? 3 : 14),
                    ),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 2, offset: const Offset(0, 1)),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        text,
                        style: TextStyle(fontSize: 13.2, color: isDark ? Colors.white : const Color(0xFF111B21), height: 1.38),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            timeStr,
                            style: TextStyle(fontSize: 9.5, color: isDark ? Colors.white60 : Colors.black54),
                          ),
                          if (isAdmin) ...[
                            const SizedBox(width: 3),
                            Icon(LucideIcons.checkCheck, size: 13, color: isDark ? const Color(0xFF53BDEB) : const Color(0xFF0284C7)),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return widgets;
  }

  Widget _actionPill({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        height: 27,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _metaDropdown({
    required String value,
    required Color color,
    required bool isDark,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Container(
      height: 27,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.18 : 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: items.any((i) => i.value == value) ? value : items.first.value,
          isDense: true,
          dropdownColor: isDark ? const Color(0xFF1E262B) : Colors.white,
          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: isDark ? Colors.white : color),
          items: items,
          onChanged: _isUpdatingMeta ? null : onChanged,
        ),
      ),
    );
  }
}
