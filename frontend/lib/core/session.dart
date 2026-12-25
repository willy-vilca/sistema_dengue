import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';

class SessionController extends ChangeNotifier {
  SessionController(this.api) {
    api.onUnauthorized = () {
      if (user != null) clearLocal();
    };
  }
  final ApiClient api;
  final _storage = const FlutterSecureStorage();
  Json? user;
  Json institution = {
    'name': 'Dengue360',
    'locality': 'Ica, Perú',
    'contact': '',
    'has_logo': false,
  };
  bool loading = true;
  int institutionRevision = 0;
  String? startupError;
  Future<void> loadInstitution({bool notify = true}) async {
    institution = await api.get('/institution/public');
    institutionRevision++;
    if (notify) notifyListeners();
  }

  Future<void> restore() async {
    loading = true;
    startupError = null;
    notifyListeners();
    try {
      await loadInstitution(notify: false);
      if (!kIsWeb) api.token = await _storage.read(key: 'session');
      if (kIsWeb || api.token != null) {
        try {
          user = await api.get('/auth/me');
          if (kIsWeb && user!['role'] != 'admin') await logout();
        } on ApiFailure catch (error) {
          if (error.status == 401) {
            await clearLocal(notify: false);
          } else {
            rethrow;
          }
        }
      }
    } catch (error) {
      startupError = error is ApiFailure
          ? error.message
          : 'No se pudo restaurar la sesión.';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> login(String email, String password) async {
    final result = await api.request(
      'POST',
      '/auth/login',
      body: {
        'email': email.trim(),
        'password': password,
        'client': kIsWeb ? 'web' : 'mobile',
      },
    ) as Json;
    if (!kIsWeb) {
      api.token = result['token'] as String;
      try {
        await _storage.write(key: 'session', value: api.token);
      } catch (_) {
        try {
          await api.request('POST', '/auth/logout');
        } finally {
          api.token = null;
        }
        throw const ApiFailure('No se pudo guardar la sesión de forma segura.');
      }
    }
    user = Map<String, dynamic>.from(result['user'] as Map);
    notifyListeners();
  }

  Future<void> refreshUser() async {
    user = await api.get('/auth/me');
    notifyListeners();
  }

  Future<void> logout() async {
    await api.request('POST', '/auth/logout');
    await clearLocal();
  }

  Future<void> clearLocal({bool notify = true}) async {
    api.token = null;
    user = null;
    if (!kIsWeb) await _storage.delete(key: 'session');
    if (notify) notifyListeners();
  }
}
