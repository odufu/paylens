import 'dart:math';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:mspay/core/constants/ticket_meta.dart';
import 'package:mspay/core/localization/app_strings.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/features/chatbot/data/models/chat_message_model.dart';
import 'package:mspay/features/chatbot/domain/repositories/chat_repository.dart';

class ChatProvider extends ChangeNotifier {
  final ChatRepository _chatRepository;
  final _uuid = const Uuid();
  final List<ChatMessageModel> _messages = [];
  bool _isTyping = false;

  bool _isAgentMode = false;
  bool _isAiMode = false;
  String _languageCode = 'en';
  String? _activeTicketId;
  Map<String, dynamic>? _activeTicket;
  StreamSubscription? _streamSub;
  StreamSubscription? _activeTicketSub;
  StreamSubscription? _ticketUnreadSub;
  bool _hasUnreadMessages = false;

  List<ChatMessageModel> get messages => _messages;
  bool get isTyping => _isTyping;
  bool get isAgentMode => _isAgentMode;
  bool get isAiMode => _isAiMode;
  String get languageCode => _languageCode;
  String? get activeTicketId => _activeTicketId;
  Map<String, dynamic>? get activeTicket => _activeTicket;
  bool get hasUnreadMessages => _hasUnreadMessages;

  String _langName(String code) {
    switch (code) {
      case 'ha':
        return 'Hausa';
      case 'ig':
        return 'Igbo';
      case 'yo':
        return 'Yorùbá';
      default:
        return 'English';
    }
  }

  ChatProvider(this._chatRepository) {
    // Reset conversation when user changes
    SupabaseService.client.auth.onAuthStateChange.listen((data) {
      disconnectLiveAgent();
      startUnreadListener();
    });
    startUnreadListener();
  }

  String _getUserName() {
    final user = SupabaseService.client.auth.currentUser;
    if (user != null) {
      final fullName = user.userMetadata?['full_name']?.toString();
      if (fullName != null && fullName.isNotEmpty) return fullName;
      if (user.phone != null && user.phone!.isNotEmpty) return user.phone!;
      if (user.email != null && user.email!.isNotEmpty) return user.email!.split('@').first;
    }
    return 'Customer';
  }

  /// Sends a message either to the AI Assistant (in user's preferred language)
  /// or directly to the live admin support desk.
  Future<void> sendMessage(String text, {String? languageCode}) async {
    if (languageCode != null && languageCode.isNotEmpty) {
      _languageCode = languageCode;
    }
    if (_isAiMode || !_isAgentMode) {
      await askAiAssistant(text, languageCode: _languageCode);
    } else {
      await sendLiveMessage(text);
    }
  }

  void switchToAiMode({String languageCode = 'en'}) {
    _languageCode = languageCode;
    _isAiMode = true;
    notifyListeners();
  }

  void switchToLiveMode() {
    _isAiMode = false;
    notifyListeners();
  }

  Future<void> askAiAssistant(String text, {required String languageCode}) async {
    _languageCode = languageCode;
    final userMsg = ChatMessageModel(
      id: _uuid.v4(),
      text: text,
      isUser: true,
      timestamp: DateTime.now(),
    );
    _messages.add(userMsg);
    _isTyping = true;
    notifyListeners();

    try {
      final reply = await _chatRepository.getReply(
        text,
        _messages,
        language: languageCode,
      );
      _messages.add(
        ChatMessageModel(
          id: _uuid.v4(),
          text: reply,
          isUser: false,
          timestamp: DateTime.now(),
          quickReplies: [
            AppStrings.get('chat_quick_live', code: languageCode),
          ],
        ),
      );
    } catch (e) {
      debugPrint('AI assistant error: $e');
      _messages.add(
        ChatMessageModel(
          id: _uuid.v4(),
          text: AppStrings.get('chat_ai_error', code: languageCode),
          isUser: false,
          timestamp: DateTime.now(),
          quickReplies: [
            AppStrings.get('chat_quick_live', code: languageCode),
          ],
        ),
      );
    } finally {
      _isTyping = false;
      notifyListeners();
    }
  }

  void startUnreadListener() {
    final uid = SupabaseService.client.auth.currentUser?.id;
    if (uid == null) {
      _hasUnreadMessages = false;
      notifyListeners();
      return;
    }

    _ticketUnreadSub?.cancel();
    _ticketUnreadSub = SupabaseService.client
        .from('support_tickets')
        .stream(primaryKey: ['id'])
        .eq('profile_id', uid)
        .listen((data) {
          if (data.isNotEmpty) {
            final hasUnread = data.any((row) =>
                (row['user_unread'] as bool? ?? false) &&
                TicketMeta.isOpen(row['status']?.toString()));
            if (_hasUnreadMessages != hasUnread) {
              _hasUnreadMessages = hasUnread;
              notifyListeners();
            }
          }
        });
  }

  Future<void> connectToLiveAgent({
    String? transactionId,
    String? ticketIdOverride,
    String? customTitle,
    String? issueCategory,
    String languageCode = 'en',
  }) async {
    _languageCode = languageCode;
    final uid = SupabaseService.client.auth.currentUser?.id;
    if (uid == null) return;

    _isTyping = true;
    _isAiMode = false;
    notifyListeners();

    try {
      final titleToUse = customTitle ?? (transactionId != null ? 'Transaction Dispute' : 'Live Support Chat');
      final resolvedCategory = issueCategory ??
          (transactionId != null
              ? TicketMeta.inferCategoryFromText(titleToUse)
              : 'general');

      Map<String, dynamic>? existing;
      if (ticketIdOverride != null && ticketIdOverride.isNotEmpty) {
        existing = await SupabaseService.client
            .from('support_tickets')
            .select()
            .eq('id', ticketIdOverride)
            .eq('profile_id', uid)
            .maybeSingle();
      } else {
        // 1. Check for existing open ticket
        final openStatuses = ['escalated', 'in_progress', 'waiting_customer', 'awaiting_admin'];
        final query = SupabaseService.client
            .from('support_tickets')
            .select()
            .eq('profile_id', uid)
            .inFilter('status', openStatuses);

        existing = transactionId != null
            ? await query.eq('transaction_id', transactionId).order('created_at', ascending: false).limit(1).maybeSingle()
            : await query.eq('title', 'Live Support Chat').order('created_at', ascending: false).limit(1).maybeSingle();
      }

      String ticketId;
      if (existing != null && existing['id'] != null) {
        ticketId = existing['id'].toString();
        _activeTicket = Map<String, dynamic>.from(existing);
      } else {
        ticketId = _generateTicketId();
        final langTag = '[Language: ${_langName(languageCode)}]';
        final newRow = {
          'id': ticketId,
          'profile_id': uid,
          'transaction_id': transactionId,
          'title': titleToUse,
          'description': transactionId != null
              ? 'Reported transaction issue. $langTag'
              : 'Real-time conversation with customer. $langTag',
          'issue_category': resolvedCategory,
          'status': 'escalated',
          'priority': 'normal',
          'admin_unread': true,
          'user_unread': false,
        };
        await SupabaseService.client.from('support_tickets').insert(newRow);
        _activeTicket = newRow;
      }

      _activeTicketId = ticketId;
      _isAgentMode = true;

      // Stream active ticket metadata (status, category, resolution note) live
      _activeTicketSub?.cancel();
      _activeTicketSub = SupabaseService.client
          .from('support_tickets')
          .stream(primaryKey: ['id'])
          .eq('id', ticketId)
          .listen((rows) {
            if (rows.isNotEmpty) {
              _activeTicket = Map<String, dynamic>.from(rows.first);
              notifyListeners();
            }
          });

      // 2. Fetch existing messages
      final msgRes = await SupabaseService.client
          .from('support_messages')
          .select()
          .eq('ticket_id', ticketId)
          .order('created_at', ascending: true);

      _messages.clear();
      
      final userName = _getUserName();
      _messages.add(
        ChatMessageModel(
          id: _uuid.v4(),
          text: AppStrings.get(
            'chat_live_welcome',
            code: _languageCode,
            params: {'name': userName},
          ),
          isUser: false,
          timestamp: DateTime.now(),
          quickReplies: [
            AppStrings.get('chat_quick_fund', code: _languageCode),
            AppStrings.get('chat_quick_pending', code: _languageCode),
            AppStrings.get('chat_quick_ai', code: _languageCode),
          ],
        ),
      );

      if (msgRes != null) {
        final list = List<Map<String, dynamic>>.from(msgRes);
        for (final m in list) {
          _messages.add(
            ChatMessageModel(
              id: m['id'] ?? _uuid.v4(),
              text: m['message'] ?? '',
              isUser: !(m['is_admin'] as bool),
              timestamp: m['created_at'] != null ? DateTime.parse(m['created_at'].toString()) : DateTime.now(),
            ),
          );
        }
      }

      // Mark user unread to false
      await SupabaseService.client
          .from('support_tickets')
          .update({'user_unread': false})
          .eq('id', ticketId);

      _hasUnreadMessages = false;

      // 3. Subscribe to real-time updates
      _streamSub?.cancel();
      _streamSub = SupabaseService.client
          .from('support_messages')
          .stream(primaryKey: ['id'])
          .eq('ticket_id', ticketId)
          .listen((data) async {
            if (data.isNotEmpty) {
              bool newAdminMessageReceived = false;
              for (final row in data) {
                final msgId = row['id'];
                final text = row['message'] ?? '';
                final isAdminMsg = row['is_admin'] as bool;
                final createdAt = row['created_at'] != null ? DateTime.parse(row['created_at'].toString()) : DateTime.now();

                final exists = _messages.any((m) => m.id == msgId);
                if (!exists) {
                  _messages.add(
                    ChatMessageModel(
                      id: msgId,
                      text: text,
                      isUser: !isAdminMsg,
                      timestamp: createdAt,
                    ),
                  );
                  if (isAdminMsg) {
                    newAdminMessageReceived = true;
                  }
                }
              }

              if (newAdminMessageReceived) {
                await SupabaseService.client
                    .from('support_tickets')
                    .update({'user_unread': false})
                    .eq('id', ticketId);
              }
              
              _messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));
              notifyListeners();
            }
          });

    } catch (e) {
      debugPrint('Failed to initialize live agent chat: $e. Falling back to local bot.');
      _isAgentMode = false;
    } finally {
      _isTyping = false;
      notifyListeners();
    }
  }

  Future<void> sendLiveMessage(String text) async {
    final uid = SupabaseService.client.auth.currentUser?.id;
    if (uid == null || _activeTicketId == null) return;

    final localMsgId = _uuid.v4();
    _messages.add(
      ChatMessageModel(
        id: localMsgId,
        text: text,
        isUser: true,
        timestamp: DateTime.now(),
      ),
    );
    notifyListeners();

    try {
      await SupabaseService.client.from('support_messages').insert({
        'id': localMsgId,
        'ticket_id': _activeTicketId,
        'sender_id': uid,
        'message': text,
        'is_admin': false,
      });

      await SupabaseService.client.from('support_tickets').update({
        'admin_unread': true,
        'user_unread': false,
      }).eq('id', _activeTicketId!);
    } catch (e) {
      debugPrint('Error sending live message to Supabase: $e');
    }
  }

  void disconnectLiveAgent() {
    _streamSub?.cancel();
    _streamSub = null;
    _activeTicketSub?.cancel();
    _activeTicketSub = null;
    _ticketUnreadSub?.cancel();
    _ticketUnreadSub = null;
    _isAgentMode = false;
    _activeTicketId = null;
    _activeTicket = null;
    clearChat();
  }

  void clearChat() {
    _messages.clear();
    notifyListeners();
  }

  String _generateTicketId() {
    final rand = Random().nextInt(89999) + 10000;
    return '#TKT-$rand';
  }

  @override
  void dispose() {
    _streamSub?.cancel();
    _activeTicketSub?.cancel();
    _ticketUnreadSub?.cancel();
    super.dispose();
  }
}
