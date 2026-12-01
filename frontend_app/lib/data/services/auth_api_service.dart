import 'dart:convert';

import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../core/services/storage_service.dart';

import 'package:http/http.dart' as http;

import '../../core/constants/api_constants.dart';
import '../../core/network/api_headers.dart';
import '../models/auth_response.dart';
import '../models/user_model.dart';

class AuthApiService {
  static Future<Map<String, dynamic>> accountRequest(
    String route,
    Map<String, dynamic> data, {
    bool patch = false,
  }) async {
    final token = await StorageService.getToken();
    if (token == null) throw Exception('Vui lòng đăng nhập lại');
    final uri = Uri.parse('${ApiConstants.baseUrl}/auth/$route');
    final response = patch
        ? await http.patch(
            uri,
            headers: ApiHeaders.auth(token),
            body: jsonEncode(data),
          )
        : await http.post(
            uri,
            headers: ApiHeaders.auth(token),
            body: jsonEncode(data),
          );
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw Exception(_extractErrorMessage(result));
    }
    return result;
  }

  static Future<Map<String, dynamic>> signInMethods() async {
    final token = await StorageService.getToken();
    if (token == null) throw Exception('Vui lòng đăng nhập lại');
    final response = await http.get(
      Uri.parse('${ApiConstants.baseUrl}/auth/sign-in-methods'),
      headers: ApiHeaders.auth(token),
    );
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw Exception(_extractErrorMessage(result));
    }
    return result;
  }

  static Future<AuthResponse> appleLogin({String? linkPassword}) async {
    final challenge = await http.post(
      Uri.parse('${ApiConstants.baseUrl}/auth/apple/challenge'),
      headers: ApiHeaders.json,
    );
    final challengeData = jsonDecode(challenge.body);
    if (challenge.statusCode != 200) {
      throw Exception(_extractErrorMessage(challengeData));
    }
    final nonce = challengeData['nonce'] as String;
    final credential = await SignInWithApple.getAppleIDCredential(
      scopes: [
        AppleIDAuthorizationScopes.email,
        AppleIDAuthorizationScopes.fullName,
      ],
      nonce: nonce,
    );
    if (credential.identityToken == null) {
      throw Exception('Apple không trả về token');
    }
    final name = [
      credential.givenName,
      credential.familyName,
    ].whereType<String>().join(' ').trim();
    if (linkPassword != null) {
      final result = await accountRequest('apple/link', {
        'identityToken': credential.identityToken,
        'nonce': nonce,
        'currentPassword': linkPassword,
        if (name.isNotEmpty) 'fullName': name,
      });
      return AuthResponse.fromJson(result);
    }
    final response = await http.post(
      Uri.parse('${ApiConstants.baseUrl}/auth/apple'),
      headers: ApiHeaders.json,
      body: jsonEncode({
        'identityToken': credential.identityToken,
        'nonce': nonce,
        if (name.isNotEmpty) 'fullName': name,
      }),
    );
    final result = jsonDecode(response.body);
    if (response.statusCode != 200) {
      throw Exception(_extractErrorMessage(result));
    }
    return AuthResponse.fromJson(result);
  }

  // 1. Đăng ký tài khoản
  static Future<AuthResponse> register({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final response = await http.post(
      Uri.parse(ApiConstants.register),
      headers: ApiHeaders.json,
      body: jsonEncode({
        'email': email,
        'password': password,
        'fullName': fullName,
      }),
    );

    final responseData = jsonDecode(response.body);

    if (response.statusCode == 201 || response.statusCode == 200) {
      return AuthResponse.fromJson(responseData);
    } else {
      final errorMessage = _extractErrorMessage(responseData);
      throw Exception(errorMessage);
    }
  }

  // 2. Đăng nhập
  static Future<AuthResponse> login({
    required String email,
    required String password,
  }) async {
    final response = await http.post(
      Uri.parse(ApiConstants.login),
      headers: ApiHeaders.json,
      body: jsonEncode({'email': email, 'password': password}),
    );

    final responseData = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return AuthResponse.fromJson(responseData);
    } else {
      final errorMessage = _extractErrorMessage(responseData);
      throw Exception(errorMessage);
    }
  }

  // 3. Quên mật khẩu
  static Future<AuthResponse> forgotPassword({required String email}) async {
    final response = await http.post(
      Uri.parse(ApiConstants.forgotPassword),
      headers: ApiHeaders.json,
      body: jsonEncode({'email': email}),
    );

    final responseData = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return AuthResponse.fromJson(responseData);
    } else {
      final errorMessage = _extractErrorMessage(responseData);
      throw Exception(errorMessage);
    }
  }

  // 4. Đặt lại mật khẩu với Token
  static Future<AuthResponse> resetPassword({
    required String token,
    required String newPassword,
  }) async {
    final response = await http.post(
      Uri.parse(ApiConstants.resetPassword),
      headers: ApiHeaders.json,
      body: jsonEncode({'token': token, 'newPassword': newPassword}),
    );

    final responseData = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return AuthResponse.fromJson(responseData);
    } else {
      final errorMessage = _extractErrorMessage(responseData);
      throw Exception(errorMessage);
    }
  }

  // 5. Lấy thông tin tài khoản hiện tại (Me)
  static Future<UserModel> getMe(String token) async {
    final response = await http.get(
      Uri.parse(ApiConstants.getMe),
      headers: ApiHeaders.auth(token),
    );

    final responseData = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return UserModel.fromJson(responseData);
    } else {
      final errorMessage = _extractErrorMessage(responseData);
      throw Exception(errorMessage);
    }
  }

  // Trích xuất thông điệp báo lỗi từ NestJS Exception Filter Response
  static String _extractErrorMessage(dynamic responseData) {
    if (responseData is Map && responseData.containsKey('message')) {
      final msg = responseData['message'];
      if (msg is List) {
        return msg.join(', ');
      }
      return msg.toString();
    }
    return 'Đã có lỗi xảy ra. Vui lòng thử lại.';
  }
}
