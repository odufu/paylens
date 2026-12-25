class UserProfileEntity {
  final String id;
  final String fullName;
  final String? phone;
  final String? email;
  final String role;
  final String? avatarUrl;
  final int loyaltyPoints;

  const UserProfileEntity({
    required this.id,
    required this.fullName,
    this.phone,
    this.email,
    this.role = 'user',
    this.avatarUrl,
    this.loyaltyPoints = 0,
  });

  UserProfileEntity copyWith({
    String? id,
    String? fullName,
    String? phone,
    String? email,
    String? role,
    String? avatarUrl,
    int? loyaltyPoints,
  }) {
    return UserProfileEntity(
      id: id ?? this.id,
      fullName: fullName ?? this.fullName,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      role: role ?? this.role,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      loyaltyPoints: loyaltyPoints ?? this.loyaltyPoints,
    );
  }
}
