import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/user_model.dart';

class StorageService {
  static const _secure = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  static const _sessionKey = 'finance_auth_session_v2';
  static const _userKey = 'user_data';
  static Map<String, dynamic>? _webSession;
  static int _generation = 0;
  static int get generation => _generation;
  static Future<void> _writes = Future.value();
  static Future<T> _mutate<T>(Future<T> Function() work) {
    final result = _writes.then((_) => work());
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  static Future<void> _removeLegacyToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
  }

  static Future<Map<String, dynamic>?> _session() async {
    await _writes;
    await _removeLegacyToken();
    if (kIsWeb) return _webSession;
    final encoded = await _secure.read(key: _sessionKey);
    if (encoded == null) return null;
    try {
      return jsonDecode(encoded) as Map<String, dynamic>;
    } catch (_) {
      await _secure.delete(key: _sessionKey);
      return null;
    }
  }

  static Future<bool> saveSession(
    String accessToken,
    String? refreshToken, {
    int? expectedGeneration,
  }) {
    final captured = expectedGeneration ?? ++_generation;
    return _mutate(() async {
      if (captured != _generation) return false;
      await _removeLegacyToken();
      final value = <String, dynamic>{'accessToken': accessToken};
      if (!kIsWeb) {
        if (refreshToken == null) {
          throw StateError('Missing refresh credential');
        }
        value['refreshToken'] = refreshToken;
        await _secure.write(key: _sessionKey, value: jsonEncode(value));
      } else {
        _webSession = value;
      }
      return true;
    });
  }

  static Future<String?> getToken() async =>
      (await _session())?['accessToken'] as String?;
  static Future<String?> getRefreshToken() async =>
      kIsWeb ? null : (await _session())?['refreshToken'] as String?;

  static Future<bool> clearAuthData() {
    _generation++;
    return _mutate(() async {
      _webSession = null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('auth_token');
      await prefs.remove(_userKey);
      if (!kIsWeb) await _secure.delete(key: _sessionKey);
      return true;
    });
  }

  static Future<bool> saveUser(UserModel user) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.setString(_userKey, jsonEncode(user.toJson()));
  }

  static Future<UserModel?> getUser() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_userKey);
    if (json == null) return null;
    try {
      return UserModel.fromJson(jsonDecode(json));
    } catch (_) {
      return null;
    }
  }
}
