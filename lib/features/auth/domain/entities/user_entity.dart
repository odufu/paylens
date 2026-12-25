class UserEntity {
  final String id;
  final String phone;
  final String? email;

  const UserEntity({
    required this.id,
    required this.phone,
    this.email,
  });
}
