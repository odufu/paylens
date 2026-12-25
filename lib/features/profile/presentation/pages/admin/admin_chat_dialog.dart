import 'dart:async';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/supabase_service.dart';

/// Admin chat dialog for responding to support tickets.
class AdminChatDialog extends StatefulWidget {
  final Map<String, dynamic> ticket;
  const AdminChatDialog({super.key, required this.ticket});

  @override
  State<AdminChatDialog> createState() => _AdminChatDialogState();
}

class _AdminChatDialogState extends State<AdminChatDialog> {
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
      await SupabaseService.client
          .from('support_tickets')
          .update({'admin_unread': false})
          .eq('id', ticketId);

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
                _messages.sort((a, b) =>
                    a['created_at'].toString().compareTo(b['created_at'].toString()));
              });
              _scrollToBottom();
            }
          });
    } catch (e) {
      debugPrint('Failed to load admin chat: $e');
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
      await SupabaseService.client
          .from('support_tickets')
          .update({'user_unread': true, 'admin_unread': false})
          .eq('id', ticketId);
    } catch (e) {
      debugPrint('Failed to send admin support message: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: isDark ? const Color(0xFF161920) : Colors.white,
      child: Container(
        width: MediaQuery.of(context).size.width * 0.85,
        height: MediaQuery.of(context).size.height * 0.7,
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Chat with ${widget.ticket['profiles']?['full_name'] ?? 'User'}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      Text(
                        'Ticket: ${widget.ticket['title']}',
                        style: const TextStyle(color: AppColors.textGrey, fontSize: 11),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(LucideIcons.x),
                ),
              ],
            ),
            const Divider(),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator(color: AppColors.primaryForest))
                  : _messages.isEmpty
                      ? const Center(child: Text('No messages yet. Send a response below.', style: TextStyle(color: AppColors.textGrey, fontSize: 13)))
                      : ListView.builder(
                          controller: _scrollController,
                          itemCount: _messages.length,
                          itemBuilder: (context, index) {
                            final m = _messages[index];
                            final isAdmin = m['is_admin'] as bool? ?? false;
                            return Align(
                              alignment: isAdmin ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: isAdmin ? AppColors.primaryForest : (isDark ? Colors.white12 : Colors.grey.shade200),
                                  borderRadius: BorderRadius.only(
                                    topLeft: const Radius.circular(12),
                                    topRight: const Radius.circular(12),
                                    bottomLeft: Radius.circular(isAdmin ? 12 : 2),
                                    bottomRight: Radius.circular(isAdmin ? 2 : 12),
                                  ),
                                ),
                                child: Text(
                                  m['message'] ?? '',
                                  style: TextStyle(color: isAdmin ? Colors.white : (isDark ? Colors.white : AppColors.textDark), fontSize: 13),
                                ),
                              ),
                            );
                          },
                        ),
            ),
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _msgController,
                    decoration: InputDecoration(
                      hintText: 'Type your message...',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    ),
                    onSubmitted: (_) => _sendMessage(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: _sendMessage,
                  icon: Icon(LucideIcons.sendHorizontal, color: isDark ? const Color(0xFF3B8C6C) : AppColors.primaryForest),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
