import 'package:mspay/features/auth/domain/entities/user_profile_entity.dart';

class UserProfileModel extends UserProfileEntity {
  const UserProfileModel({
    required super.id,
    required super.fullName,
    super.phone,
    super.email,
    super.role = 'user',
    super.avatarUrl,
    super.loyaltyPoints,
  });

  factory UserProfileModel.fromJson(Map<String, dynamic> json) {
    final rawPhone = json['phone']?.toString();
    final rawEmail = json['email']?.toString();
    return UserProfileModel(
      id: json['id'] as String,
      fullName: (json['full_name'] ?? json['fullName'] ?? 'PayLenze User') as String,
      phone: (rawPhone != null && rawPhone.isNotEmpty) ? rawPhone : null,
      email: (rawEmail != null && rawEmail.isNotEmpty) ? rawEmail : null,
      role: (json['role'] ?? 'user').toString().toLowerCase(),
      avatarUrl: (json['avatar_url'] ?? json['avatarUrl']) as String?,
      loyaltyPoints: ((json['loyalty_points'] ?? json['loyaltyPoints'] ?? 0) as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'full_name': fullName,
      'phone': phone,
      'email': email,
      'role': role,
      'avatar_url': avatarUrl,
      'loyalty_points': loyaltyPoints,
    };
  }
}
