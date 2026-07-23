import 'dart:async';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'admin_shared_widgets.dart';

/// WhatsApp Web Style Support Desk Console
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
  String _searchQuery = '';
  Map<String, dynamic>? _activeTicket;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final escalatedTickets = widget.tickets.where((t) => t['status'] == 'escalated').toList();
    final resolvedTickets = widget.tickets.where((t) => t['status'] == 'resolved').toList();
    final unreadTickets = widget.tickets.where((t) => t['admin_unread'] == true).toList();

    // Filter tickets based on status & search
    final filteredTickets = widget.tickets.where((t) {
      bool matchesStatus = true;
      if (_selectedStatusFilter == 'escalated') matchesStatus = t['status'] == 'escalated';
      if (_selectedStatusFilter == 'resolved') matchesStatus = t['status'] == 'resolved';

      bool matchesSearch = true;
      if (_searchQuery.isNotEmpty) {
        final query = _searchQuery.toLowerCase();
        final name = (t['profiles']?['full_name'] ?? '').toString().toLowerCase();
        final email = (t['profiles']?['email'] ?? '').toString().toLowerCase();
        final title = (t['title'] ?? '').toString().toLowerCase();
        final id = (t['id'] ?? '').toString().toLowerCase();

        matchesSearch = name.contains(query) || email.contains(query) || title.contains(query) || id.contains(query);
      }

      return matchesStatus && matchesSearch;
    }).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 850;

        return Column(
          children: [
            // Top Support KPI & Controls Banner
            Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
                            'WhatsApp Web Style Live Support Console',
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
                  const SizedBox(height: 16),

                  // KPI Summary Cards
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: isDesktop ? (constraints.maxWidth - 76) / 4 : (constraints.maxWidth - 52) / 2,
                        child: AdminMetricCard(
                          title: 'NEEDS ACTION',
                          value: '${escalatedTickets.length}',
                          icon: LucideIcons.alertTriangle,
                          accentColor: Colors.orange,
                          isDark: isDark,
                        ),
                      ),
                      SizedBox(
                        width: isDesktop ? (constraints.maxWidth - 76) / 4 : (constraints.maxWidth - 52) / 2,
                        child: AdminMetricCard(
                          title: 'UNREAD CHATS',
                          value: '${unreadTickets.length}',
                          icon: LucideIcons.messageSquare,
                          accentColor: AppColors.errorRed,
                          isDark: isDark,
                        ),
                      ),
                      SizedBox(
                        width: isDesktop ? (constraints.maxWidth - 76) / 4 : (constraints.maxWidth - 52) / 2,
                        child: AdminMetricCard(
                          title: 'RESOLVED TICKETS',
                          value: '${resolvedTickets.length}',
                          icon: LucideIcons.checkCircle2,
                          accentColor: AppColors.successGreen,
                          isDark: isDark,
                        ),
                      ),
                      SizedBox(
                        width: isDesktop ? (constraints.maxWidth - 76) / 4 : (constraints.maxWidth - 52) / 2,
                        child: AdminMetricCard(
                          title: 'TOTAL DISPUTES',
                          value: '${widget.tickets.length}',
                          icon: LucideIcons.headphones,
                          accentColor: AppColors.primaryForest,
                          isDark: isDark,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // WhatsApp Web Layout Container
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 0),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF141A1E) : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isDark ? Colors.white10 : Colors.grey.shade200,
                  ),
                ),
                child: isDesktop
                    ? Row(
                        children: [
                          // Left WhatsApp Chats List Sidebar
                          SizedBox(
                            width: 360,
                            child: _buildChatListSidebar(
                              filteredTickets: filteredTickets,
                              escalatedCount: escalatedTickets.length,
                              resolvedCount: resolvedTickets.length,
                              totalCount: widget.tickets.length,
                              isDark: isDark,
                            ),
                          ),

                          VerticalDivider(
                            width: 1,
                            thickness: 1,
                            color: isDark ? Colors.white10 : Colors.grey.shade200,
                          ),

                          // Right WhatsApp Active Conversation Pane
                          Expanded(
                            child: _activeTicket != null
                                ? AdminLiveChatPane(
                                    key: ValueKey(_activeTicket!['id']),
                                    ticket: _activeTicket!,
                                    isDark: isDark,
                                    onResolveTicket: () async {
                                      await widget.onResolveTicket(_activeTicket!['id']);
                                      await widget.onRefresh();
                                      setState(() {
                                        _activeTicket = null;
                                      });
                                    },
                                  )
                                : _buildEmptyConversationPlaceholder(isDark),
                          ),
                        ],
                      )
                    : _buildChatListSidebar(
                        filteredTickets: filteredTickets,
                        escalatedCount: escalatedTickets.length,
                        resolvedCount: resolvedTickets.length,
                        totalCount: widget.tickets.length,
                        isDark: isDark,
                        isMobile: true,
                      ),
              ),
            ),
            const SizedBox(height: 20),
          ],
        );
      },
    );
  }

  /// WhatsApp Style Left Chat Threads List Sidebar
  Widget _buildChatListSidebar({
    required List<Map<String, dynamic>> filteredTickets,
    required int escalatedCount,
    required int resolvedCount,
    required int totalCount,
    required bool isDark,
    bool isMobile = false,
  }) {
    return Column(
      children: [
        // Search & Filter Header Bar
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: isDark ? Colors.white10 : Colors.grey.shade200),
            ),
          ),
          child: Column(
            children: [
              // Search Input
              TextField(
                controller: _searchController,
                onChanged: (val) => setState(() => _searchQuery = val),
                style: TextStyle(fontSize: 13, color: isDark ? Colors.white : AppColors.textDark),
                decoration: InputDecoration(
                  hintText: 'Search chats or customer name...',
                  hintStyle: TextStyle(color: isDark ? Colors.white38 : Colors.grey.shade400, fontSize: 13),
                  prefixIcon: const Icon(LucideIcons.search, size: 16),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF1E262B) : const Color(0xFFF3F5F7),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.primaryForest, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Filter Choice Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildFilterChip('Needs Action', 'escalated', escalatedCount, isDark),
                    const SizedBox(width: 6),
                    _buildFilterChip('Resolved', 'resolved', resolvedCount, isDark),
                    const SizedBox(width: 6),
                    _buildFilterChip('All', 'all', totalCount, isDark),
                  ],
                ),
              ),
            ],
          ),
        ),

        // List of Chat Threads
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
                            Icon(LucideIcons.checkCheck, size: 40, color: AppColors.successGreen.withValues(alpha: 0.8)),
                            const SizedBox(height: 12),
                            const Text(
                              'No customer chats found.',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: filteredTickets.length,
                      separatorBuilder: (context, index) => Divider(
                        height: 1,
                        thickness: 1,
                        color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100,
                      ),
                      itemBuilder: (context, index) {
                        final ticket = filteredTickets[index];
                        final isSelected = _activeTicket != null && _activeTicket!['id'] == ticket['id'];
                        final hasUnread = ticket['admin_unread'] == true;
                        final profile = ticket['profiles'];
                        final name = profile?['full_name'] ?? profile?['email']?.toString().split('@').first ?? 'Customer';
                        final email = profile?['email'] ?? '';
                        final isEscalated = ticket['status'] == 'escalated';

                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          selected: isSelected,
                          selectedTileColor: isDark ? AppColors.primaryForest.withValues(alpha: 0.2) : const Color(0xFFEAF2EE),
                          onTap: () {
                            if (isMobile) {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => Scaffold(
                                    appBar: AppBar(
                                      title: Text('Chat with $name'),
                                      backgroundColor: AppColors.primaryForest,
                                      foregroundColor: Colors.white,
                                    ),
                                    body: AdminLiveChatPane(
                                      ticket: ticket,
                                      isDark: isDark,
                                      onResolveTicket: () async {
                                        await widget.onResolveTicket(ticket['id']);
                                        await widget.onRefresh();
                                        if (context.mounted) Navigator.pop(context);
                                      },
                                    ),
                                  ),
                                ),
                              ).then((_) => widget.onRefresh());
                            } else {
                              setState(() {
                                _activeTicket = ticket;
                              });
                            }
                          },
                          leading: Stack(
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: AppColors.primaryForest.withValues(alpha: 0.15),
                                child: Text(
                                  name.substring(0, name.isNotEmpty ? 1 : 0).toUpperCase(),
                                  style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryForest),
                                ),
                              ),
                              if (hasUnread)
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  child: Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: AppColors.errorRed,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: isDark ? const Color(0xFF141A1E) : Colors.white, width: 2),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          title: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  name,
                                  style: TextStyle(
                                    fontWeight: hasUnread ? FontWeight.w900 : FontWeight.bold,
                                    fontSize: 14,
                                    color: isDark ? Colors.white : AppColors.textDark,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                ticket['created_at'] != null ? ticket['created_at'].toString().split('T').first : '',
                                style: const TextStyle(fontSize: 10, color: AppColors.textGrey),
                              ),
                            ],
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 4),
                              Text(
                                ticket['title'] ?? 'Support Inquiry',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: hasUnread ? FontWeight.w700 : FontWeight.normal,
                                  color: isDark ? Colors.white70 : AppColors.textDark.withValues(alpha: 0.8),
                                ),
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isEscalated ? Colors.orange.withValues(alpha: 0.15) : AppColors.successGreen.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      isEscalated ? 'NEEDS ACTION' : 'RESOLVED',
                                      style: TextStyle(
                                        color: isEscalated ? Colors.orange : AppColors.successGreen,
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      email,
                                      style: const TextStyle(fontSize: 10, color: AppColors.textGrey),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  /// Placeholder when no conversation is selected on Desktop
  Widget _buildEmptyConversationPlaceholder(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppColors.primaryForest.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              LucideIcons.messageSquare,
              size: 56,
              color: AppColors.primaryForest,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Pay Lenses WhatsApp Web Support Console',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : AppColors.textDark,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Select a customer conversation thread from the left panel\nto respond live to user support disputes and questions.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textGrey, fontSize: 13, height: 1.5),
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
        fontSize: 11,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    );
  }
}

/// WhatsApp Web Style Live Chat Pane for Admin Response
class AdminLiveChatPane extends StatefulWidget {
  final Map<String, dynamic> ticket;
  final bool isDark;
  final Future<void> Function() onResolveTicket;

  const AdminLiveChatPane({
    super.key,
    required this.ticket,
    required this.isDark,
    required this.onResolveTicket,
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

  @override
  void initState() {
    super.initState();
    _loadMessagesAndSubscribe();
  }

  @override
  void dispose() {
    _chatSubscription?.cancel();
    _msgController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadMessagesAndSubscribe() async {
    final ticketId = widget.ticket['id'];
    try {
      // Mark ticket admin_unread to false
      await SupabaseService.client.from('support_tickets').update({'admin_unread': false}).eq('id', ticketId);

      final res = await SupabaseService.client
          .from('support_messages')
          .select()
          .eq('ticket_id', ticketId)
          .order('created_at', ascending: true);

      if (res != null && mounted) {
        setState(() {
          _messages.clear();
          _messages.addAll(List<Map<String, dynamic>>.from(res));
          _isLoading = false;
        });
        _scrollToBottom();
      }

      // Realtime websocket stream subscription
      _chatSubscription = SupabaseService.client
          .from('support_messages')
          .stream(primaryKey: ['id'])
          .eq('ticket_id', ticketId)
          .listen((data) {
            if (data.isNotEmpty && mounted) {
              setState(() {
                for (final row in data) {
                  final msgId = row['id'];
                  final exists = _messages.any((m) => m['id'] == msgId);
                  if (!exists) _messages.add(row);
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
    final ticketId = widget.ticket['id'];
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

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final profile = widget.ticket['profiles'];
    final name = profile?['full_name'] ?? profile?['email']?.toString().split('@').first ?? 'Customer';
    final email = profile?['email'] ?? '';
    final isEscalated = widget.ticket['status'] == 'escalated';

    return Column(
      children: [
        // WhatsApp Style Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E262B) : const Color(0xFFF0F4F2),
            border: Border(bottom: BorderSide(color: isDark ? Colors.white10 : Colors.grey.shade200)),
            borderRadius: const BorderRadius.only(topRight: Radius.circular(20)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: AppColors.primaryForest,
                    child: Text(
                      name.substring(0, name.isNotEmpty ? 1 : 0).toUpperCase(),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: isDark ? Colors.white : AppColors.textDark),
                      ),
                      Row(
                        children: [
                          Text(email, style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: isEscalated ? Colors.orange.withValues(alpha: 0.15) : AppColors.successGreen.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              isEscalated ? 'NEEDS ACTION' : 'RESOLVED',
                              style: TextStyle(
                                color: isEscalated ? Colors.orange : AppColors.successGreen,
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              if (isEscalated)
                ElevatedButton.icon(
                  onPressed: widget.onResolveTicket,
                  icon: const Icon(LucideIcons.checkCircle, size: 14),
                  label: const Text('Mark Resolved'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.successGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
            ],
          ),
        ),

        // Linked Ticket Problem Banner
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          color: isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFFEF8EC),
          child: Row(
            children: [
              const Icon(LucideIcons.alertCircle, size: 16, color: Colors.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Issue: ${widget.ticket['title']} — ${widget.ticket['description']}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: isDark ? Colors.white70 : AppColors.textDark),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),

        // Live Chat Messages Stream Panel (WhatsApp Wallpaper Feel)
        Expanded(
          child: Container(
            color: isDark ? const Color(0xFF0D1114) : const Color(0xFFEFEAE2),
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: AppColors.primaryForest))
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final m = _messages[index];
                      final isAdmin = m['is_admin'] as bool? ?? false;
                      final text = m['message'] ?? '';
                      final timeStr = m['created_at'] != null ? DateFormat('hh:mm a').format(DateTime.parse(m['created_at'])) : '';

                      return Align(
                        alignment: isAdmin ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 500),
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: isAdmin
                                ? (isDark ? const Color(0xFF005C4B) : const Color(0xFFE2F7CB))
                                : (isDark ? const Color(0xFF1E262B) : Colors.white),
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(14),
                              topRight: const Radius.circular(14),
                              bottomLeft: Radius.circular(isAdmin ? 14 : 2),
                              bottomRight: Radius.circular(isAdmin ? 2 : 14),
                            ),
                            boxShadow: [
                              BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 1)),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                text,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isAdmin
                                      ? (isDark ? Colors.white : AppColors.textDark)
                                      : (isDark ? Colors.white : AppColors.textDark),
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text(
                                    timeStr,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: isAdmin
                                          ? (isDark ? Colors.white70 : Colors.black54)
                                          : AppColors.textGrey,
                                    ),
                                  ),
                                  if (isAdmin) ...[
                                    const SizedBox(width: 4),
                                    const Icon(LucideIcons.checkCheck, size: 13, color: AppColors.primaryForest),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),

        // Input Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E262B) : const Color(0xFFF0F4F2),
            border: Border(top: BorderSide(color: isDark ? Colors.white10 : Colors.grey.shade200)),
            borderRadius: const BorderRadius.only(bottomRight: Radius.circular(20)),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _msgController,
                  onSubmitted: (_) => _sendMessage(),
                  style: TextStyle(fontSize: 13, color: isDark ? Colors.white : AppColors.textDark),
                  decoration: InputDecoration(
                    hintText: 'Type your message to $name...',
                    hintStyle: TextStyle(color: isDark ? Colors.white38 : Colors.grey.shade400, fontSize: 13),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    filled: true,
                    fillColor: isDark ? const Color(0xFF141A1E) : Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: const BorderSide(color: AppColors.primaryForest, width: 1.5),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: _sendMessage,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: const BoxDecoration(color: AppColors.primaryForest, shape: BoxShape.circle),
                  child: const Icon(LucideIcons.sendHorizontal, color: Colors.white, size: 18),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
