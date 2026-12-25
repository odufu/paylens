import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:mspay/core/utils/phone_utils.dart';
import 'package:mspay/features/auth/domain/entities/user_entity.dart';

class UserModel extends UserEntity {
  const UserModel({
    required super.id,
    required super.phone,
    super.email,
  });

  factory UserModel.fromSupabase(User supabaseUser) {
    final rawPhone = (supabaseUser.phone != null && supabaseUser.phone!.isNotEmpty)
        ? supabaseUser.phone!
        : (supabaseUser.userMetadata?['phone']?.toString() ?? '');
    final normalizedPhone = rawPhone.isNotEmpty ? PhoneUtils.normalize(rawPhone) : '';
    final rawEmail = supabaseUser.email;

    return UserModel(
      id: supabaseUser.id,
      phone: normalizedPhone,
      email: (rawEmail != null && rawEmail.isNotEmpty) ? rawEmail : null,
    );
  }
}
