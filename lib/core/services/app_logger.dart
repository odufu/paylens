import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:mspay/core/services/supabase_service.dart';

/// Non-blocking, fire-and-forget app activity logger backed by `public.log_app_activity`.
/// Server derives `actor_id` & `actor_role` from the JWT and scrubs sensitive metadata keys.
class AppLogger {
  static final RegExp _sensitiveKeyPattern = RegExp(
    r'(password|pin|bvn|otp|secret|api_key|public_key|webhook|token|authorization|card_num|cvv|hash)',
    caseSensitive: false,
  );

  static Map<String, dynamic> _scrub(Map<String, dynamic>? input) {
    if (input == null || input.isEmpty) return const {};
    final out = <String, dynamic>{};
    input.forEach((key, value) {
      if (_sensitiveKeyPattern.hasMatch(key)) {
        out[key] = '[REDACTED]';
      } else if (value is Map<String, dynamic>) {
        out[key] = _scrub(value);
      } else {
        out[key] = value;
      }
    });
    return out;
  }

  static void log({
    required String category,
    required String action,
    String severity = 'info',
    required String summary,
    String? targetType,
    String? targetId,
    Map<String, dynamic>? metadata,
  }) {
    unawaited(_send(
      category: category,
      action: action,
      severity: severity,
      summary: summary,
      targetType: targetType,
      targetId: targetId,
      metadata: _scrub(metadata),
    ));
  }

  static Future<void> _send({
    required String category,
    required String action,
    required String severity,
    required String summary,
    String? targetType,
    String? targetId,
    required Map<String, dynamic> metadata,
  }) async {
    try {
      if (SupabaseService.client.auth.currentUser == null) return;
      await SupabaseService.client.rpc('log_app_activity', params: {
        'p_category': category,
        'p_action': action,
        'p_severity': severity,
        'p_summary': summary,
        'p_target_type': targetType,
        'p_target_id': targetId,
        'p_metadata': metadata,
      });
    } catch (e) {
      debugPrint('AppLogger skipped: $e');
    }
  }
}
