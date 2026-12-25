import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:mspay/core/localization/app_strings.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/services/push_notification_service.dart';
import 'package:mspay/features/notifications/presentation/pages/notification_screen.dart';
import 'package:mspay/main.dart';

class NotificationModel {
  final String id;
  final String title;
  final String body;
  final String category;
  bool isRead;
  final DateTime createdAt;
  final String? actionType;
  final String? actionLabel;
  final Map<String, dynamic> actionPayload;

  NotificationModel({
    required this.id,
    required this.title,
    required this.body,
    required this.category,
    this.isRead = false,
    required this.createdAt,
    this.actionType,
    this.actionLabel,
    this.actionPayload = const {},
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'category': category,
        'isRead': isRead,
        'createdAt': createdAt.toIso8601String(),
        'actionType': actionType,
        'actionLabel': actionLabel,
        'actionPayload': actionPayload,
      };

  factory NotificationModel.fromJson(Map<String, dynamic> json) => NotificationModel(
        id: json['id'],
        title: json['title'],
        body: json['body'],
        category: json['category'],
        isRead: json['isRead'] ?? false,
        createdAt: DateTime.parse(json['createdAt'] ?? DateTime.now().toIso8601String()),
        actionType: json['actionType']?.toString(),
        actionLabel: json['actionLabel']?.toString(),
        actionPayload: json['actionPayload'] is Map
            ? Map<String, dynamic>.from(json['actionPayload'] as Map)
            : const {},
      );
}

class NotificationProvider extends ChangeNotifier {
  static const String kycAlertId = 'kyc-required-persistent';

  List<NotificationModel> _notifications = [];
  bool _isLoading = false;
  bool _kycAlertRequired = false;
  String _languageCode = 'en';
  String? _userId;
  RealtimeChannel? _notifChannel;

  String get languageCode => _languageCode;

  List<NotificationModel> get notifications {
    final base = _notifications
        .where((n) => n.id != kycAlertId && !(_kycAlertRequired && n.id == 'kyc-alert-1'))
        .toList();
    if (!_kycAlertRequired) return base;
    return [
      NotificationModel(
        id: kycAlertId,
        title: AppStrings.get('kyc_notif_title', code: _languageCode),
        body: AppStrings.get('kyc_notif_body', code: _languageCode),
        category: 'alerts',
        isRead: false,
        createdAt: DateTime.now(),
        actionType: 'kyc',
        actionLabel: AppStrings.get('kyc_notif_action', code: _languageCode),
      ),
      ...base,
    ];
  }

  /// Updates the language used for system-generated pinned and fallback notifications.
  void syncLanguage(String code) {
    final normalized = (code == 'ha' || code == 'ig' || code == 'yo') ? code : 'en';
    if (_languageCode == normalized) return;
    _languageCode = normalized;
    notifyListeners();
  }

  bool get isLoading => _isLoading;
  bool get hasUnreadKycAlert => _kycAlertRequired;
  int get unreadCount => notifications.where((n) => !n.isRead).length;

  /// Keeps the KYC verification notification pinned and unread until fulfilled.
  void syncKycAlert({required bool kycVerified}) {
    final shouldRequire = !kycVerified;
    if (_kycAlertRequired == shouldRequire) return;
    _kycAlertRequired = shouldRequire;
    notifyListeners();
  }

  NotificationProvider() {
    _loadSavedLanguage();
    _initUserListener();
  }

  Future<void> _loadSavedLanguage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('app_language_code');
      if (saved != null && saved != _languageCode) {
        _languageCode = saved;
        notifyListeners();
      }
    } catch (_) {}
  }

  void _initUserListener() {
    final currentSession = SupabaseService.client.auth.currentSession;
    if (currentSession != null) {
      _userId = currentSession.user.id;
      loadNotifications();
      _subscribeNotifications(_userId!);
    }
    SupabaseService.client.auth.onAuthStateChange.listen((data) {
      final session = data.session;
      if (session != null) {
        _userId = session.user.id;
        loadNotifications();
        _subscribeNotifications(_userId!);
      } else {
        _unsubscribeNotifications();
        _userId = null;
        _kycAlertRequired = false;
        _notifications = [];
        notifyListeners();
      }
    });
  }

  void _subscribeNotifications(String uid) {
    _unsubscribeNotifications();
    _notifChannel = SupabaseService.client
        .channel('notifications_live:$uid')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'profile_id',
            value: uid,
          ),
          callback: (payload) {
            if (payload.eventType == PostgresChangeEvent.insert) {
              final rec = payload.newRecord;
              final title = (rec['title'] ?? '').toString().trim();
              final body = (rec['body'] ?? '').toString().trim();
              final category = (rec['category'] ?? 'promos').toString();
              final navCtx = PayLenzeApp.rootNavigatorKey.currentContext;
              if (navCtx != null && title.isNotEmpty) {
                PushNotificationService.showLocalPushNotification(
                  navCtx,
                  title: title,
                  body: body,
                  category: category,
                  onTap: () {
                    PayLenzeApp.rootNavigatorKey.currentState?.push(
                      MaterialPageRoute(builder: (_) => const NotificationScreen()),
                    );
                  },
                );
              }
            }
            loadNotifications();
          },
        )
        .subscribe();
  }

  void _unsubscribeNotifications() {
    _notifChannel?.unsubscribe();
    _notifChannel = null;
  }

  @override
  void dispose() {
    _unsubscribeNotifications();
    super.dispose();
  }

  Future<void> loadNotifications() async {
    final uid = _userId;
    if (uid == null) {
      await _loadLocalNotifications();
      return;
    }

    _isLoading = true;
    notifyListeners();

    try {
      final data = await SupabaseService.client
          .from('notifications')
          .select()
          .eq('profile_id', uid)
          .order('created_at', ascending: false);

      if (data != null) {
        _notifications = (data as List).map((n) {
          final rawPayload = n['action_payload'];
          return NotificationModel(
            id: n['id'].toString(),
            title: (n['title'] ?? '').toString(),
            body: (n['body'] ?? '').toString(),
            category: (n['category'] ?? 'promos').toString(),
            isRead: n['is_read'] ?? false,
            createdAt: DateTime.parse(n['created_at'].toString()),
            actionType: n['action_type']?.toString(),
            actionLabel: n['action_label']?.toString(),
            actionPayload: rawPayload is Map
                ? Map<String, dynamic>.from(rawPayload)
                : const {},
          );
        }).toList();
        await _saveLocalNotifications();
      }
    } catch (e) {
      debugPrint('Failed to load notifications from Supabase: $e. Falling back to local storage.');
      await _loadLocalNotifications();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> addNotification(
    BuildContext context, {
    required String title,
    required String body,
    required String category,
  }) async {
    final uid = _userId;
    final newId = DateTime.now().millisecondsSinceEpoch.toString();
    final newNotif = NotificationModel(
      id: newId,
      title: title,
      body: body,
      category: category,
      createdAt: DateTime.now(),
    );

    // 1. Instantly display Local Push Banner overlay!
    PushNotificationService.showLocalPushNotification(
      context,
      title: title,
      body: body,
      category: category,
    );

    // 2. Insert locally
    _notifications.insert(0, newNotif);
    notifyListeners();
    await _saveLocalNotifications();

    // 3. Try inserting to database
    if (uid != null) {
      try {
        await SupabaseService.client.from('notifications').insert({
          'profile_id': uid,
          'title': title,
          'body': body,
          'category': category,
          'is_read': false,
        });
      } catch (e) {
        debugPrint('Failed to persist notification in Supabase: $e');
      }
    }
  }

  Future<void> markAllAsRead() async {
    for (var n in _notifications) {
      if (n.id != kycAlertId) {
        n.isRead = true;
      }
    }
    notifyListeners();
    await _saveLocalNotifications();

    final uid = _userId;
    if (uid != null) {
      try {
        await SupabaseService.client
            .from('notifications')
            .update({'is_read': true})
            .eq('profile_id', uid);
      } catch (e) {
        debugPrint('Failed to mark all as read in Supabase: $e');
      }
    }
  }

  Future<void> markAsRead(String id) async {
    // Persistent KYC alert stays unread until the user completes verification.
    if (id == kycAlertId) return;
    final index = _notifications.indexWhere((n) => n.id == id);
    if (index != -1) {
      _notifications[index].isRead = true;
      notifyListeners();
      await _saveLocalNotifications();

      final uid = _userId;
      if (uid != null && !id.contains('-')) { // Local only IDs won't update in Supabase
        try {
          await SupabaseService.client
              .from('notifications')
              .update({'is_read': true})
              .eq('id', id);
        } catch (e) {
          debugPrint('Failed to mark single notification as read: $e');
        }
      }
    }
  }

  Future<void> _loadLocalNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('local_notifications');
    if (raw != null) {
      final List decoded = jsonDecode(raw);
      _notifications = decoded.map((e) => NotificationModel.fromJson(e)).toList();
    } else {
      _notifications = _getDefaultNotifications();
    }
  }

  Future<void> _saveLocalNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    final data = _notifications.map((e) => e.toJson()).toList();
    await prefs.setString('local_notifications', jsonEncode(data));
  }

  List<NotificationModel> _getDefaultNotifications() {
    return [
      NotificationModel(
        id: 'welcome-1',
        title: AppStrings.get('welcome_notif_title', code: _languageCode),
        body: AppStrings.get('welcome_notif_body', code: _languageCode),
        category: 'promos',
        isRead: false,
        createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
      ),
      NotificationModel(
        id: 'kyc-alert-1',
        title: AppStrings.get('kyc_notif_title', code: _languageCode),
        body: AppStrings.get('kyc_notif_body', code: _languageCode),
        category: 'alerts',
        isRead: false,
        createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        actionType: 'kyc',
        actionLabel: AppStrings.get('kyc_notif_action', code: _languageCode),
      ),
    ];
  }
}
