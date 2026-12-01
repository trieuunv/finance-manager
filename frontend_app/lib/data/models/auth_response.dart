import 'user_model.dart';

class AuthResponse {
  final String message;
  final UserModel? user;
  final String? accessToken;
  final String? refreshToken;
  final String? challengeToken;
  final bool requiresTwoFactor;

  AuthResponse({
    required this.message,
    this.user,
    this.accessToken,
    this.refreshToken,
    this.challengeToken,
    this.requiresTwoFactor = false,
  });

  factory AuthResponse.fromJson(Map<String, dynamic> json) {
    return AuthResponse(
      message: json['message'] ?? '',
      user: json['user'] != null ? UserModel.fromJson(json['user']) : null,
      accessToken: json['accessToken'],
      refreshToken: json['refreshToken'],
      challengeToken: json['challengeToken'],
      requiresTwoFactor: json['requiresTwoFactor'] == true,
    );
  }
}
