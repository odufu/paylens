import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/features/chatbot/presentation/state/chat_provider.dart';
import 'package:mspay/features/chatbot/data/models/chat_message_model.dart';

/// User-facing WhatsApp-style Live Customer Support Chat Screen
class ChatbotScreen extends StatefulWidget {
  final String? initialText;
  final String? transactionId;
  const ChatbotScreen({super.key, this.initialText, this.transactionId});

  @override
  State<ChatbotScreen> createState() => _ChatbotScreenState();
}

class _ChatbotScreenState extends State<ChatbotScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chatProvider = Provider.of<ChatProvider>(context, listen: false);
      chatProvider.connectToLiveAgent(transactionId: widget.transactionId);
      if (widget.initialText != null) {
        chatProvider.sendMessage(widget.initialText!);
      }
    });
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _handleSend(ChatProvider chatProvider) {
    final text = _messageController.text.trim();
    if (text.isNotEmpty) {
      chatProvider.sendMessage(text);
      _messageController.clear();
      _scrollToBottom();
    }
  }

  void _handleQuickReply(ChatProvider chatProvider, String replyText) {
    chatProvider.sendMessage(replyText);
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final chatProvider = Provider.of<ChatProvider>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (chatProvider.messages.isNotEmpty) {
      _scrollToBottom();
    }

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0D1114) : const Color(0xFFEFEAE2),
      appBar: AppBar(
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: AppColors.accentLime.withValues(alpha: 0.2),
              child: const Icon(
                LucideIcons.headphones,
                color: AppColors.accentLime,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Pay Lenses Customer Support',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Colors.green,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Text(
                      'Online • WhatsApp Live Desk',
                      style: TextStyle(
                        fontSize: 10,
                        color: AppColors.textLightGrey,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        backgroundColor: AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            children: [
              // Linked Transaction Context Banner (if any)
              if (widget.transactionId != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFFEF8EC),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.receipt, size: 16, color: AppColors.primaryForest),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Linked Transaction Reference: ${widget.transactionId}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : AppColors.textDark,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),

              // WhatsApp Chat Messages Panel
              Expanded(
                child: ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  itemCount: chatProvider.messages.length,
                  itemBuilder: (context, index) {
                    final msg = chatProvider.messages[index];
                    return _buildMessageBubble(msg, chatProvider, isDark);
                  },
                ),
              ),

              // TYPING INDICATOR
              if (chatProvider.isTyping)
                Padding(
                  padding: const EdgeInsets.only(left: 16, bottom: 12, top: 4),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 14,
                        backgroundColor: isDark ? Colors.white12 : Colors.grey.shade200,
                        child: const Icon(
                          LucideIcons.headphones,
                          size: 14,
                          color: AppColors.primaryForest,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1E262B) : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4, offset: const Offset(0, 1)),
                          ],
                        ),
                        child: Text(
                          'Support Desk is typing...',
                          style: TextStyle(
                            fontSize: 12,
                            fontStyle: FontStyle.italic,
                            color: isDark ? Colors.white70 : AppColors.textGrey,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // INPUT BAR (WhatsApp Style)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E262B) : const Color(0xFFF0F4F2),
                  border: Border(top: BorderSide(color: isDark ? Colors.white10 : Colors.grey.shade200)),
                ),
                child: SafeArea(
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _messageController,
                          onSubmitted: (_) => _handleSend(chatProvider),
                          style: TextStyle(color: isDark ? Colors.white : AppColors.textDark, fontSize: 14),
                          decoration: InputDecoration(
                            hintText: 'Message customer support...',
                            hintStyle: TextStyle(color: isDark ? Colors.white38 : Colors.grey.shade400, fontSize: 14),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            filled: true,
                            fillColor: isDark ? const Color(0xFF141A1E) : Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none,
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: const BorderSide(color: AppColors.primaryForest, width: 1.5),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: () => _handleSend(chatProvider),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: const BoxDecoration(
                            color: AppColors.primaryForest,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            LucideIcons.sendHorizontal,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessageModel msg, ChatProvider chatProvider, bool isDark) {
    final bool isUser = msg.isUser;

    return Column(
      crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isUser) ...[
              CircleAvatar(
                radius: 14,
                backgroundColor: AppColors.primaryForest,
                child: const Icon(
                  LucideIcons.headphones,
                  size: 13,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 520),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                margin: const EdgeInsets.only(bottom: 4),
                decoration: BoxDecoration(
                  color: isUser
                      ? (isDark ? const Color(0xFF005C4B) : const Color(0xFFE2F7CB))
                      : (isDark ? const Color(0xFF1E262B) : Colors.white),
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(isUser ? 16 : 2),
                    bottomRight: Radius.circular(isUser ? 2 : 16),
                  ),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4, offset: const Offset(0, 1)),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      msg.text,
                      style: TextStyle(
                        color: isUser
                            ? (isDark ? Colors.white : AppColors.textDark)
                            : (isDark ? Colors.white : AppColors.textDark),
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          DateFormat('hh:mm a').format(msg.timestamp),
                          style: TextStyle(
                            fontSize: 10,
                            color: isUser
                                ? (isDark ? Colors.white70 : Colors.black54)
                                : AppColors.textGrey,
                          ),
                        ),
                        if (isUser) ...[
                          const SizedBox(width: 4),
                          const Icon(LucideIcons.checkCheck, size: 13, color: AppColors.primaryForest),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),

        // Quick Reply Suggestions (if any)
        if (!isUser && msg.quickReplies != null && msg.quickReplies!.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(left: 36.0, bottom: 12.0, top: 4.0),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: msg.quickReplies!.map((reply) {
                return GestureDetector(
                  onTap: () => _handleQuickReply(chatProvider, reply),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1A2226) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.primaryForest.withValues(alpha: 0.4),
                        width: 1,
                      ),
                    ),
                    child: Text(
                      reply,
                      style: const TextStyle(
                        color: AppColors.primaryForest,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}
