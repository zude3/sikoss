import 'package:flutter/foundation.dart';

import '../../domain/models/record.dart';
import '../services/api_service.dart';

class AuthRepository extends ChangeNotifier {
  AuthRepository(String baseUrl) {
    service = ApiService(baseUrl, () => _token);
  }

  late final ApiService service;
  String? _token;
  RecordData? _user;
  RecordData? get user => _user;

  Future<void> signIn({
    required String email,
    required String password,
    String? name,
  }) async {
    final result = await service.request(
      'POST',
      name == null ? '/auth/login' : '/auth/register',
      body: {'email': email, 'password': password, 'name': ?name},
    ) as Json;
    _token = result['token'] as String;
    _user = RecordData(result['user'] as Json);
    notifyListeners();
  }

  Future<void> signOut() async {
    try {
      await service.request('POST', '/auth/logout');
    } on ApiProblem {
      // The on-device session still ends when the network is unavailable.
    } finally {
      _token = null;
      _user = null;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    service.close();
    super.dispose();
  }
}
