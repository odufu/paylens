import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:mspay/core/services/supabase_service.dart';

/// Generates a stable, privacy-preserving salted SHA-256 device hash and
/// registers it server-side to help detect multi-account mule rings.
class DeviceFingerprintService {
  static const String _storageKey = 'paylenses_device_install_id';
  static const String _pepper = 'paylenses_df_v1';
  static String? _cachedHash;

  static Future<String> getDeviceHash() async {
    if (_cachedHash != null && _cachedHash!.isNotEmpty) {
      return _cachedHash!;
    }

    final prefs = await SharedPreferences.getInstance();
    var installId = prefs.getString(_storageKey);
    if (installId == null || installId.isEmpty) {
      installId = const Uuid().v4();
      await prefs.setString(_storageKey, installId);
    }

    final platform = kIsWeb ? 'web' : defaultTargetPlatform.name;
    final raw = '$_pepper:$platform:$installId';
    _cachedHash = sha256.convert(utf8.encode(raw)).toString();
    return _cachedHash!;
  }

  static Future<void> registerCurrentDevice({String appVersion = '1.0.0'}) async {
    try {
      final hash = await getDeviceHash();
      final platform = kIsWeb ? 'web' : defaultTargetPlatform.name;
      await SupabaseService.client.rpc('register_device_fingerprint', params: {
        'p_device_hash': hash,
        'p_platform': platform,
        'p_device_model': platform,
        'p_app_version': appVersion,
      });
    } catch (e) {
      debugPrint('Device fingerprint registration skipped: $e');
    }
  }
}
