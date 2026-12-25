import 'package:mspay/core/error/failures.dart';
import 'package:mspay/features/auth/domain/repositories/auth_repository.dart';

class SignUpUseCase {
  final AuthRepository repository;

  SignUpUseCase(this.repository);

  Future<Result<void>> call({
    required String phone,
    required String password,
    required String fullName,
    String? email,
  }) {
    return repository.signUp(
      phone: phone,
      password: password,
      fullName: fullName,
      email: email,
    );
  }
}
