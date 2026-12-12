import '../../../data/repositories/auth_repository.dart';
import '../../core/async_view_model.dart';

class LoginViewModel extends AsyncViewModel<bool> {
  LoginViewModel(this.repository);
  final AuthRepository repository;
  Future<bool> submit({
    required String email,
    required String password,
    String? name,
  }) => run(() async {
    await repository.signIn(email: email, password: password, name: name);
    return true;
  });
}
