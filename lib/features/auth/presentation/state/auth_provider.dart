import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:local_auth/local_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:mspay/core/constants/api_constants.dart';
import 'package:mspay/core/services/app_logger.dart';
import 'package:mspay/core/services/device_fingerprint_service.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/features/auth/domain/entities/user_entity.dart';
import 'package:mspay/features/auth/domain/entities/user_profile_entity.dart';
import 'package:mspay/features/auth/domain/repositories/auth_repository.dart';
import 'package:mspay/features/auth/domain/usecases/get_profile_usecase.dart';
import 'package:mspay/features/auth/domain/usecases/sign_in_usecase.dart';
import 'package:mspay/features/auth/domain/usecases/sign_out_usecase.dart';
import 'package:mspay/features/auth/domain/usecases/sign_up_usecase.dart';
import 'package:mspay/features/auth/domain/usecases/sign_in_with_google_usecase.dart';
import 'package:mspay/features/auth/domain/usecases/update_profile_name_usecase.dart';
import 'package:mspay/features/auth/domain/usecases/upload_avatar_usecase.dart';

class AuthProvider extends ChangeNotifier {
  final SignInUseCase signInUseCase;
  final SignInWithGoogleUseCase signInWithGoogleUseCase;
  final SignUpUseCase signUpUseCase;
  final SignOutUseCase signOutUseCase;
  final GetProfileUseCase getProfileUseCase;
  final UpdateProfileNameUseCase updateProfileNameUseCase;
  final UploadAvatarUseCase uploadAvatarUseCase;
  final AuthRepository authRepository;

  UserEntity? _currentUser;
  UserProfileEntity? _userProfile;
  bool _isLoading = false;

  final LocalAuthentication _localAuth = LocalAuthentication();
  bool _biometricsEnabled = false;
  bool _hasTransactionPin = false;
  bool _phoneVerified = false;

  bool _isSessionLocked = false;
  String? _cachedPhone;
  String? _cachedEmail;
  String? _cachedName;
  String? _cachedRole;
  String? _cachedAvatarUrl;

  // Getters
  UserEntity? get user => _currentUser;
  bool get isAuthenticated => _currentUser != null;
  bool get isLoading => _isLoading;
  UserProfileEntity? get profile => _userProfile;

  bool get isSessionLocked => _isSessionLocked;
  String? get cachedPhone => _cachedPhone;
  String? get cachedEmail => _cachedEmail;
  String? get cachedName => _cachedName;
  String? get cachedAvatarUrl => _cachedAvatarUrl;

  String get userFullName => _userProfile?.fullName ?? _cachedName ?? 'PayLenze User';
  String get userPhone => (_userProfile?.phone?.isNotEmpty == true)
      ? _userProfile!.phone!
      : ((_currentUser?.phone.isNotEmpty == true)
          ? _currentUser!.phone
          : (_cachedPhone ?? ''));
  String get userEmail => (_userProfile?.email?.isNotEmpty == true)
      ? _userProfile!.email!
      : ((_currentUser?.email?.isNotEmpty == true)
          ? _currentUser!.email!
          : (_cachedEmail ?? ''));
  String get userId => _currentUser?.id ?? '';
  String? get avatarUrl => (_userProfile?.avatarUrl?.isNotEmpty == true)
      ? _userProfile!.avatarUrl
      : ((_cachedAvatarUrl?.isNotEmpty == true) ? _cachedAvatarUrl : null);
  String get userRole => (_userProfile?.role ?? _cachedRole ?? 'user').toLowerCase();
  bool get isAdmin => userRole == 'admin';
  bool get isSupport => userRole == 'support';
  bool get isStaff => const {'admin', 'accountant', 'support'}.contains(userRole);

  bool get biometricsEnabled => _biometricsEnabled;
  bool get hasTransactionPin => _hasTransactionPin;
  bool get phoneVerified => _phoneVerified;

  static String? validateNewPassword(String? value) {
    if (value == null || value.length < 8) {
      return 'Password must be at least 8 characters';
    }
    if (!RegExp(r'[A-Za-z]').hasMatch(value) || !RegExp(r'[0-9]').hasMatch(value)) {
      return 'Include at least one letter and one number';
    }
    if (value.length > 128) {
      return 'Password is too long';
    }
    return null;
  }

  void lockSession() {
    _isSessionLocked = true;
    notifyListeners();
  }

  void unlockSession() {
    _isSessionLocked = false;
    notifyListeners();
  }

  AuthProvider({
    required this.signInUseCase,
    required this.signInWithGoogleUseCase,
    required this.signUpUseCase,
    required this.signOutUseCase,
    required this.getProfileUseCase,
    required this.updateProfileNameUseCase,
    required this.uploadAvatarUseCase,
    required this.authRepository,
  }) {
    _initializeAuthListener();
  }

  /// Initialize auth listener to reactively update session state
  void _initializeAuthListener() {
    _currentUser = authRepository.currentUser;
    if (_currentUser != null) {
      _loadCachedProfile(lockIfCached: true).then((_) => _fetchProfile());
    }

    authRepository.onAuthStateChanged.listen((user) async {
      final previousUserId = _currentUser?.id;
      _currentUser = user;
      if (_currentUser != null) {
        if (previousUserId != null && previousUserId != _currentUser!.id) {
          _userProfile = null;
          await _clearCachedProfile();
        }
        await _loadCachedProfile(lockIfCached: false);
        await _fetchProfile();
      } else {
        _userProfile = null;
        await _clearCachedProfile();
        notifyListeners();
      }
    });
  }

  /// Fetches profile information from public.profiles table
  Future<void> _fetchProfile() async {
    if (_currentUser == null) return;
    try {
      final result = await getProfileUseCase(_currentUser!.id);
      if (result.isSuccess) {
        _userProfile = result.value;
        if (_userProfile != null) {
          await _cacheProfile(_userProfile!);
        }

        // Check whether a hashed transaction PIN exists server-side (never read plaintext PIN)
        try {
          final hasPin = await SupabaseService.client.rpc('has_transaction_pin');
          _hasTransactionPin = hasPin == true;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool('has_transaction_pin', _hasTransactionPin);
          await prefs.remove('transaction_pin'); // purge any legacy plaintext PIN
        } catch (e) {
          debugPrint('Error checking transaction PIN status: $e');
        }

        // Refresh server-authoritative phone verification status
        try {
          final row = await SupabaseService.client
              .from('profiles')
              .select('phone_verified')
              .eq('id', _currentUser!.id)
              .maybeSingle();
          _phoneVerified = row?['phone_verified'] == true;
        } catch (e) {
          debugPrint('Error checking phone verification status: $e');
        }

        // Register salted device fingerprint hash for multi-account mule-ring protection
        DeviceFingerprintService.registerCurrentDevice();

        notifyListeners();
      } else {
        debugPrint('Error fetching profile from use case: ${result.failure}');
      }
    } catch (e) {
      debugPrint('Error fetching profile: $e');
    }
  }

  Future<void> _loadCachedProfile({bool lockIfCached = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.getString('cached_profile_id');
      final activeUserId = _currentUser?.id;

      // Never hydrate cached profile data from a different user account
      if (activeUserId != null && id != null && id != activeUserId) {
        await _clearCachedProfile();
        return;
      }

      final fullName = prefs.getString('cached_profile_full_name');
      final avatarUrl = prefs.getString('cached_profile_avatar_url');
      final loyaltyPoints = prefs.getInt('cached_profile_loyalty_points') ?? 0;

      _cachedPhone = prefs.getString('cached_profile_phone');
      _cachedEmail = prefs.getString('cached_profile_email');
      _cachedName = fullName;
      _cachedRole = prefs.getString('cached_profile_role') ?? 'user';
      _cachedAvatarUrl = avatarUrl;

      if (lockIfCached &&
          ((_cachedPhone != null && _cachedPhone!.isNotEmpty) ||
              (_cachedEmail != null && _cachedEmail!.isNotEmpty))) {
        _isSessionLocked = true;
      }

      _biometricsEnabled = prefs.getBool('biometrics_enabled') ?? false;
      _hasTransactionPin = prefs.getBool('has_transaction_pin') ?? false;
      await prefs.remove('transaction_pin'); // purge legacy plaintext PIN

      if (id != null && fullName != null) {
        _userProfile = UserProfileEntity(
          id: id,
          fullName: fullName,
          phone: _cachedPhone,
          email: _cachedEmail,
          role: _cachedRole ?? 'user',
          avatarUrl: avatarUrl,
          loyaltyPoints: loyaltyPoints,
        );
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error loading cached profile: $e');
    }
  }

  Future<void> _cacheProfile(UserProfileEntity profile) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cached_profile_id', profile.id);
      await prefs.setString('cached_profile_full_name', profile.fullName);
      await prefs.setString('cached_profile_role', profile.role);
      _cachedName = profile.fullName;
      _cachedRole = profile.role;
      if (profile.avatarUrl != null) {
        await prefs.setString('cached_profile_avatar_url', profile.avatarUrl!);
        _cachedAvatarUrl = profile.avatarUrl;
      } else {
        await prefs.remove('cached_profile_avatar_url');
        _cachedAvatarUrl = null;
      }
      await prefs.setInt('cached_profile_loyalty_points', profile.loyaltyPoints);

      final phone = (profile.phone?.isNotEmpty == true)
          ? profile.phone!
          : (_currentUser?.phone ?? '');
      if (phone.isNotEmpty) {
        await prefs.setString('cached_profile_phone', phone);
        _cachedPhone = phone;
      } else {
        await prefs.remove('cached_profile_phone');
        _cachedPhone = null;
      }

      final email = (profile.email?.isNotEmpty == true)
          ? profile.email!
          : (_currentUser?.email ?? '');
      if (email.isNotEmpty) {
        await prefs.setString('cached_profile_email', email);
        _cachedEmail = email;
      } else {
        await prefs.remove('cached_profile_email');
        _cachedEmail = null;
      }
    } catch (e) {
      debugPrint('Error caching profile: $e');
    }
  }

  Future<void> _clearCachedProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('cached_profile_id');
      await prefs.remove('cached_profile_full_name');
      await prefs.remove('cached_profile_avatar_url');
      await prefs.remove('cached_profile_loyalty_points');
      await prefs.remove('cached_profile_phone');
      await prefs.remove('cached_profile_email');
      await prefs.remove('cached_profile_role');
      await prefs.remove('transaction_pin');
      await prefs.remove('has_transaction_pin');
      await prefs.remove('biometrics_enabled');
      _cachedPhone = null;
      _cachedEmail = null;
      _cachedName = null;
      _cachedRole = null;
      _cachedAvatarUrl = null;
      _hasTransactionPin = false;
      _biometricsEnabled = false;
      _phoneVerified = false;
    } catch (e) {
      debugPrint('Error clearing cached profile: $e');
    }
  }

  // --- PASSWORD & SMS OTP AUTH METHODS ---

  /// Verifies the user's current password via an isolated token request (does not disturb
  /// the active session), then updates the password in Supabase Auth.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = _currentUser;
    if (user == null) {
      throw Exception('Please log in again to change your password.');
    }
    final pwdError = validateNewPassword(newPassword);
    if (pwdError != null) {
      throw Exception(pwdError);
    }
    if (currentPassword == newPassword) {
      throw Exception('New password must be different from your current password.');
    }

    final payload = <String, String>{'password': currentPassword};
    final phone = userPhone.trim();
    final email = userEmail.trim();
    if (phone.isNotEmpty) {
      payload['phone'] = phone;
    } else if (email.isNotEmpty) {
      payload['email'] = email;
    } else {
      throw Exception('No phone or email is attached to this account.');
    }

    final verifyResp = await http.post(
      Uri.parse('${ApiConstants.supabaseUrl}/auth/v1/token?grant_type=password'),
      headers: {
        'apikey': ApiConstants.supabasePublishableKey,
        'Content-Type': 'application/json',
      },
      body: jsonEncode(payload),
    );

    if (verifyResp.statusCode != 200) {
      throw Exception('Current password is incorrect.');
    }

    await SupabaseService.client.auth.updateUser(
      UserAttributes(password: newPassword),
    );
  }

  Future<Map<String, dynamic>> _invokeSmsOtp(Map<String, dynamic> body) async {
    try {
      final resp = await SupabaseService.client.functions.invoke(
        'sms-otp',
        body: body,
      );
      if (resp.data is Map) {
        return Map<String, dynamic>.from(resp.data as Map);
      }
      return {'ok': true};
    } on FunctionException catch (e) {
      String message = 'SMS verification request failed.';
      int? retryAfter;
      final details = e.details;
      if (details is Map) {
        if (details['error'] is String && (details['error'] as String).isNotEmpty) {
          message = details['error'] as String;
        }
        if (details['retry_after_seconds'] is num) {
          retryAfter = (details['retry_after_seconds'] as num).toInt();
        }
      } else if (details is String && details.isNotEmpty) {
        try {
          final parsed = jsonDecode(details);
          if (parsed is Map && parsed['error'] is String) {
            message = parsed['error'] as String;
          }
          if (parsed is Map && parsed['retry_after_seconds'] is num) {
            retryAfter = (parsed['retry_after_seconds'] as num).toInt();
          }
        } catch (_) {
          message = details;
        }
      }
      throw SmsOtpException(message, statusCode: e.status, retryAfterSeconds: retryAfter);
    }
  }

  Future<Map<String, dynamic>> sendPhoneVerifyOtp() async {
    return _invokeSmsOtp({'action': 'send_phone_verify_otp'});
  }

  Future<Map<String, dynamic>> verifyPhoneOtp(String code) async {
    final res = await _invokeSmsOtp({
      'action': 'verify_phone_otp',
      'code': code.trim(),
    });
    if (res['verified'] == true) {
      _phoneVerified = true;
      notifyListeners();
    }
    return res;
  }

  Future<Map<String, dynamic>> sendPasswordResetOtp(String phone) async {
    return _invokeSmsOtp({
      'action': 'send_password_reset_otp',
      'phone': phone.trim(),
    });
  }

  Future<Map<String, dynamic>> verifyPasswordResetOtp({
    required String phone,
    required String code,
  }) async {
    return _invokeSmsOtp({
      'action': 'verify_password_reset_otp',
      'phone': phone.trim(),
      'code': code.trim(),
    });
  }

  Future<void> completePasswordReset({
    required String phone,
    required String resetToken,
    required String newPassword,
  }) async {
    await _invokeSmsOtp({
      'action': 'complete_password_reset',
      'phone': phone.trim(),
      'reset_token': resetToken.trim(),
      'new_password': newPassword,
    });
  }

  /// Permanently deletes (or anonymizes if financial history exists) the active user's account.
  /// Re-verifies password server-side before clearing credentials and signing out locally.
  Future<String> deleteAccount({required String password}) async {
    if (_currentUser == null) {
      throw Exception('Please log in again to delete your account.');
    }
    try {
      final resp = await SupabaseService.client.functions.invoke(
        'delete-account',
        body: {'password': password},
      );
      final data = resp.data is Map ? Map<String, dynamic>.from(resp.data as Map) : {};
      if (data['deleted'] != true) {
        throw Exception(data['error']?.toString() ?? 'Could not delete account.');
      }
      final msg = data['message']?.toString() ??
          'Your PayLenze account has been deleted.';
      await loginWithAnotherAccount();
      return msg;
    } on FunctionException catch (e) {
      String message = 'Unable to delete account right now.';
      final details = e.details;
      if (details is Map && details['error'] is String) {
        message = details['error'] as String;
      } else if (details is String && details.isNotEmpty) {
        try {
          final parsed = jsonDecode(details);
          if (parsed is Map && parsed['error'] is String) {
            message = parsed['error'] as String;
          }
        } catch (_) {
          message = details;
        }
      }
      throw Exception(message);
    }
  }

  // --- SECURITY PIN & BIOMETRICS METHODS ---

  Future<void> setBiometricsEnabled(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('biometrics_enabled', value);
      _biometricsEnabled = value;
      notifyListeners();
    } catch (e) {
      debugPrint('Error setting biometrics enabled: $e');
    }
  }

  /// Sets transaction PIN securely via server-side bcrypt RPC (never stored in plaintext).
  Future<bool> setTransactionPin(String pin) async {
    try {
      final uid = _currentUser?.id;
      if (uid == null) return false;

      await SupabaseService.client.rpc('set_transaction_pin', params: {
        'p_pin': pin,
      });

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('has_transaction_pin', true);
      await prefs.remove('transaction_pin');
      _hasTransactionPin = true;

      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Error setting transaction pin: $e');
      return false;
    }
  }

  /// Verifies transaction PIN server-side with brute-force lockout protection.
  Future<Map<String, dynamic>> verifyTransactionPin(String pin) async {
    try {
      final res = await SupabaseService.client.rpc('verify_transaction_pin', params: {
        'p_pin': pin,
      });
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
      return {'valid': false, 'error': 'PIN verification failed.'};
    } catch (e) {
      debugPrint('Error verifying transaction pin: $e');
      return {'valid': false, 'error': 'Unable to verify PIN right now.'};
    }
  }

  Future<bool> authenticateWithBiometrics(String reason) async {
    try {
      final bool canAuthenticateWithBiometrics = await _localAuth.canCheckBiometrics;
      final bool canAuthenticate = canAuthenticateWithBiometrics || await _localAuth.isDeviceSupported();

      if (!canAuthenticate) {
        debugPrint('Biometrics not available on this device');
        return false;
      }

      return await _localAuth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } catch (e) {
      debugPrint('Biometric authentication failed: $e');
      return false;
    }
  }

  /// Triggers Supabase phone + password Sign Up and passes metadata for handle_new_user trigger
  Future<void> signUp({
    required String phone,
    required String password,
    required String fullName,
    String? email,
  }) async {
    _setLoading(true);
    try {
      final result = await signUpUseCase(
        phone: phone,
        password: password,
        fullName: fullName,
        email: email,
      );
      if (result.isFailure) {
        throw Exception(result.failure!.message);
      }
    } finally {
      _setLoading(false);
    }
  }

  /// Triggers Supabase phone + password Sign In
  Future<void> signIn({
    required String phone,
    required String password,
  }) async {
    _setLoading(true);
    try {
      final result = await signInUseCase(
        phone: phone,
        password: password,
      );
      if (result.isFailure) {
        throw Exception(result.failure!.message);
      }
      _currentUser = result.value;
      await _fetchProfile();
      _isSessionLocked = false; // Unlock locked session
      AppLogger.log(
        category: 'auth',
        action: 'user_signed_in',
        severity: 'success',
        summary: 'Signed in via phone/password ($phone)',
        targetType: 'profile',
        targetId: _currentUser?.id,
      );
    } finally {
      _setLoading(false);
    }
  }

  /// Triggers Supabase Google Sign In (OAuth)
  Future<void> signInWithGoogle() async {
    _setLoading(true);
    try {
      final result = await signInWithGoogleUseCase();
      if (result.isFailure) {
        throw Exception(result.failure!.message);
      }
    } finally {
      _setLoading(false);
    }
  }

  /// Logs out active session
  Future<void> signOut() async {
    _setLoading(true);
    try {
      AppLogger.log(
        category: 'auth',
        action: 'user_signed_out',
        summary: 'User signed out',
        targetType: 'profile',
        targetId: _currentUser?.id,
      );
      final result = await signOutUseCase();
      if (result.isFailure) {
        throw Exception(result.failure!.message);
      }
      _currentUser = null;
      _userProfile = null;
      notifyListeners();
    } finally {
      _setLoading(false);
    }
  }

  /// Logs out and clears the cached session details to allow logging in with another account
  Future<void> loginWithAnotherAccount() async {
    _isSessionLocked = false;
    _cachedPhone = null;
    _cachedEmail = null;
    _cachedName = null;
    _cachedRole = null;
    _cachedAvatarUrl = null;
    await _clearCachedProfile();
    await signOut();
  }

  void _setLoading(bool val) {
    _isLoading = val;
    notifyListeners();
  }

  /// Reloads profile from database to reflect changed balance
  Future<void> refreshProfile() async {
    await _fetchProfile();
  }

  /// Updates full name in profiles table
  Future<void> updateProfileName(String newFullName) async {
    if (_currentUser == null) return;
    _setLoading(true);
    try {
      final result = await updateProfileNameUseCase(
        userId: _currentUser!.id,
        fullName: newFullName,
      );
      if (result.isFailure) {
        throw Exception(result.failure!.message);
      }

      if (_userProfile != null) {
        _userProfile = _userProfile!.copyWith(fullName: newFullName);
        await _cacheProfile(_userProfile!);
      } else {
        _cachedName = newFullName;
        await _fetchProfile();
      }
      AppLogger.log(
        category: 'auth',
        action: 'profile_name_updated',
        summary: 'Updated display name to $newFullName',
        targetType: 'profile',
        targetId: _currentUser?.id,
      );
      notifyListeners();
    } catch (e) {
      debugPrint('Error updating profile name: $e');
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  /// Uploads avatar image to 'profile' storage bucket and updates the profiles table
  Future<String?> uploadAvatar(Uint8List bytes, String fileExtension) async {
    if (_currentUser == null) return null;
    _setLoading(true);
    try {
      final result = await uploadAvatarUseCase(
        userId: _currentUser!.id,
        bytes: bytes,
        fileExtension: fileExtension,
      );
      if (result.isFailure) {
        throw Exception(result.failure!.message);
      }

      final publicUrl = result.value!;
      _cachedAvatarUrl = publicUrl;
      if (_userProfile != null) {
        _userProfile = _userProfile!.copyWith(avatarUrl: publicUrl);
        await _cacheProfile(_userProfile!);
      } else {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('cached_profile_avatar_url', publicUrl);
        await _fetchProfile();
      }
      notifyListeners();
      return publicUrl;
    } catch (e) {
      debugPrint('Error uploading avatar: $e');
      rethrow;
    } finally {
      _setLoading(false);
    }
  }
}

class SmsOtpException implements Exception {
  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;

  const SmsOtpException(
    this.message, {
    this.statusCode,
    this.retryAfterSeconds,
  });

  @override
  String toString() => message;
}
