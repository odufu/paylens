import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:mspay/core/constants/api_constants.dart';
import 'package:mspay/core/utils/phone_utils.dart';
import 'package:mspay/features/auth/data/models/user_model.dart';
import 'package:mspay/features/auth/data/models/user_profile_model.dart';

abstract class AuthRemoteDataSource {
  Future<UserModel> signIn({
    required String phone,
    required String password,
  });

  Future<void> signUp({
    required String phone,
    required String password,
    required String fullName,
    String? email,
  });

  Future<void> signOut();

  Future<void> signInWithGoogle();

  Future<UserProfileModel> getProfile(String userId);

  Future<void> updateProfileName({
    required String userId,
    required String fullName,
  });

  Future<String> uploadAvatar({
    required String userId,
    required Uint8List bytes,
    required String fileExtension,
  });

  Stream<UserModel?> get onAuthStateChanged;

  UserModel? get currentUser;
}

class AuthRemoteDataSourceImpl implements AuthRemoteDataSource {
  final SupabaseClient client;

  AuthRemoteDataSourceImpl(this.client);

  @override
  Future<void> signInWithGoogle() async {
    // 1. WEB WORKFLOW
    if (kIsWeb) {
      await client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: kIsWeb ? null : 'io.supabase.mspay://login-callback',
      );
      return;
    }

    // 2. WINDOWS DESKTOP WORKFLOW (Spotify-style System Browser OAuth Redirect)
    if (defaultTargetPlatform == TargetPlatform.windows) {
      await client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: 'io.supabase.mspay://login-callback',
      );
      return;
    }

    // 3. ANDROID / IOS NATIVE IN-APP WORKFLOW
    try {
      const webClientId = ApiConstants.googleWebClientId;

      final GoogleSignIn googleSignIn = GoogleSignIn(
        serverClientId: webClientId.isNotEmpty ? webClientId : null,
        scopes: ['email', 'profile'],
      );

      final GoogleSignInAccount? googleUser = await googleSignIn.signIn();
      if (googleUser == null) {
        throw const AuthException('Google Sign-In was cancelled by user.');
      }

      final GoogleSignInAuthentication googleAuth = await googleUser.authentication;
      final String? idToken = googleAuth.idToken;
      final String? accessToken = googleAuth.accessToken;

      if (idToken == null) {
        throw const AuthException('No Google ID Token returned. Please verify Google Cloud Credentials.');
      }

      final response = await client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: accessToken,
      );

      final loggedInUser = response.user;
      if (loggedInUser != null) {
        final String displayName = googleUser.displayName ?? 'Google User';
        final String? photoUrl = googleUser.photoUrl;

        await client.from('profiles').upsert({
          'id': loggedInUser.id,
          'full_name': displayName,
          'email': loggedInUser.email ?? googleUser.email,
          if (loggedInUser.phone != null && loggedInUser.phone!.isNotEmpty)
            'phone': PhoneUtils.normalize(loggedInUser.phone!),
          if (photoUrl != null) 'avatar_url': photoUrl,
        });
      }
    } catch (e) {
      debugPrint('Native Google Sign-In failed or unconfigured: $e. Falling back to Supabase OAuth...');
      if (e is AuthException && e.message.contains('cancelled')) {
        rethrow;
      }
      
      // Secondary Fallback: Supabase Web OAuth Flow
      await client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: 'io.supabase.mspay://login-callback',
      );
    }
  }

  @override
  UserModel? get currentUser {
    final user = client.auth.currentUser;
    return user != null ? UserModel.fromSupabase(user) : null;
  }

  @override
  Stream<UserModel?> get onAuthStateChanged {
    return client.auth.onAuthStateChange.map((data) {
      final user = data.session?.user;
      return user != null ? UserModel.fromSupabase(user) : null;
    });
  }

  @override
  Future<UserModel> signIn({
    required String phone,
    required String password,
  }) async {
    final normalizedPhone = PhoneUtils.normalize(phone);
    final response = await client.auth.signInWithPassword(
      phone: normalizedPhone,
      password: password,
    );
    if (response.user == null) {
      throw const AuthException('Failed to sign in: User is null');
    }
    return UserModel.fromSupabase(response.user!);
  }

  @override
  Future<void> signUp({
    required String phone,
    required String password,
    required String fullName,
    String? email,
  }) async {
    final normalizedPhone = PhoneUtils.normalize(phone);
    final trimmedEmail = email?.trim();
    final metadata = <String, dynamic>{
      'full_name': fullName.trim(),
      'phone': normalizedPhone,
      if (trimmedEmail != null && trimmedEmail.isNotEmpty) 'email': trimmedEmail,
    };

    final response = await client.auth.signUp(
      phone: normalizedPhone,
      password: password,
      data: metadata,
    );

    if (response.user == null) {
      throw const AuthException('Failed to create account. Please try again.');
    }
  }

  @override
  Future<void> signOut() async {
    await client.auth.signOut();
    try {
      final googleSignIn = GoogleSignIn();
      await googleSignIn.signOut();
    } catch (e) {
      debugPrint('Google Sign-Out failed: $e');
    }
  }

  @override
  Future<UserProfileModel> getProfile(String userId) async {
    Map<String, dynamic>? data = await client
        .from('profiles')
        .select()
        .eq('id', userId)
        .maybeSingle();

    if (data == null) {
      final user = client.auth.currentUser;
      if (user != null && user.id == userId) {
        final metadata = user.userMetadata;
        final String fullName = metadata?['full_name'] ?? metadata?['name'] ?? 'PayLenze User';
        final String? avatarUrl = metadata?['avatar_url'] ?? metadata?['picture'];
        final rawPhone = (user.phone != null && user.phone!.isNotEmpty)
            ? user.phone!
            : (metadata?['phone']?.toString() ?? '');
        final normalizedPhone = rawPhone.isNotEmpty ? PhoneUtils.normalize(rawPhone) : null;
        final rawEmail = (user.email != null && user.email!.isNotEmpty)
            ? user.email!
            : (metadata?['email']?.toString() ?? '');

        final Map<String, dynamic> newProfile = {
          'id': userId,
          'full_name': fullName,
          if (normalizedPhone != null && normalizedPhone.isNotEmpty) 'phone': normalizedPhone,
          if (rawEmail.isNotEmpty) 'email': rawEmail,
          if (avatarUrl != null) 'avatar_url': avatarUrl,
        };

        await client.from('profiles').upsert(newProfile);
        data = {...newProfile, 'role': 'user'};
      } else {
        throw const PostgrestException(message: 'Profile not found');
      }
    } else {
      final user = client.auth.currentUser;
      if (user != null && user.id == userId) {
        final metadata = user.userMetadata;
        final String? metaName = metadata?['full_name'] ?? metadata?['name'];
        final String? metaAvatar = metadata?['avatar_url'] ?? metadata?['picture'];
        final rawPhone = (user.phone != null && user.phone!.isNotEmpty)
            ? user.phone!
            : (metadata?['phone']?.toString() ?? '');
        final normalizedPhone = rawPhone.isNotEmpty ? PhoneUtils.normalize(rawPhone) : null;
        final metaEmail = (user.email != null && user.email!.isNotEmpty)
            ? user.email!
            : (metadata?['email']?.toString() ?? '');

        bool needsUpdate = false;
        final Map<String, dynamic> updates = {};

        if ((data['full_name'] == null ||
                data['full_name'] == 'Pay Lenses User' ||
                data['full_name'] == 'PayLenze User') &&
            metaName != null) {
          updates['full_name'] = metaName;
          needsUpdate = true;
        }
        if ((data['phone'] == null || data['phone'].toString().isEmpty) &&
            normalizedPhone != null &&
            normalizedPhone.isNotEmpty) {
          updates['phone'] = normalizedPhone;
          needsUpdate = true;
        }
        if ((data['email'] == null || data['email'].toString().isEmpty) && metaEmail.isNotEmpty) {
          updates['email'] = metaEmail;
          needsUpdate = true;
        }
        if (data['avatar_url'] == null && metaAvatar != null) {
          updates['avatar_url'] = metaAvatar;
          needsUpdate = true;
        }

        if (needsUpdate) {
          await client.from('profiles').update(updates).eq('id', userId);
          data = {...data, ...updates};
        }
      }
    }

    return UserProfileModel.fromJson(data);
  }

  @override
  Future<void> updateProfileName({
    required String userId,
    required String fullName,
  }) async {
    await client
        .from('profiles')
        .update({'full_name': fullName})
        .eq('id', userId);
  }

  @override
  Future<String> uploadAvatar({
    required String userId,
    required Uint8List bytes,
    required String fileExtension,
  }) async {
    final normalized = fileExtension.trim().toLowerCase();
    final String mimeSubtype = normalized == 'jpg'
        ? 'jpeg'
        : (const {'jpeg', 'png', 'webp'}.contains(normalized) ? normalized : 'png');
    final String storedExt = mimeSubtype == 'jpeg' ? 'jpg' : mimeSubtype;
    final fileName = '$userId.$storedExt';

    // Upload binary (upsert replaces any prior upload with the same extension)
    await client.storage.from('profile').uploadBinary(
          fileName,
          bytes,
          fileOptions: FileOptions(
            contentType: 'image/$mimeSubtype',
            upsert: true,
          ),
        );

    // Best-effort cleanup of other extensions so old avatars don't linger
    final staleFiles = ['jpg', 'png', 'webp']
        .where((ext) => ext != storedExt)
        .map((ext) => '$userId.$ext')
        .toList();
    if (staleFiles.isNotEmpty) {
      try {
        await client.storage.from('profile').remove(staleFiles);
      } catch (e) {
        debugPrint('Non-fatal cleanup of old avatar files failed: $e');
      }
    }

    // Build cache-busted public URL so updated pictures refresh immediately everywhere
    final String basePublicUrl = client.storage.from('profile').getPublicUrl(fileName);
    final String separator = basePublicUrl.contains('?') ? '&' : '?';
    final String publicUrl = '$basePublicUrl${separator}v=${DateTime.now().millisecondsSinceEpoch}';

    // Update profiles table
    await client
        .from('profiles')
        .update({'avatar_url': publicUrl})
        .eq('id', userId);

    return publicUrl;
  }
}
