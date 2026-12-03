class UserModel {
  final String? avatarUrl;
  final bool emailVerified;
  final String language;
  final bool onboardingCompleted;
  final String id;
  final String email;
  final String fullName;
  final String baseCurrency;
  final String? createdAt;

  UserModel({
    this.avatarUrl,
    this.emailVerified = false,
    this.language = 'vi',
    this.onboardingCompleted = true,
    required this.id,
    required this.email,
    required this.fullName,
    required this.baseCurrency,
    this.createdAt,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      avatarUrl: json['avatarUrl'],
      emailVerified: json['emailVerified'] ?? false,
      language: json['language'] ?? 'vi',
      onboardingCompleted: json['onboardingCompleted'] ?? true,
      id: json['id'] ?? '',
      email: json['email'] ?? '',
      fullName: json['fullName'] ?? '',
      baseCurrency: json['baseCurrency'] ?? 'VND',
      createdAt: json['createdAt'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'avatarUrl': avatarUrl,
      'emailVerified': emailVerified,
      'language': language,
      'onboardingCompleted': onboardingCompleted,
      'id': id,
      'email': email,
      'fullName': fullName,
      'baseCurrency': baseCurrency,
      'createdAt': createdAt,
    };
  }
}
