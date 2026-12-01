import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_app/data/models/user_model.dart';

void main() {
  test('old cached profiles default to unverified', () {
    final user = UserModel.fromJson({'id': 'u1', 'email': 'a@example.com'});
    expect(user.emailVerified, false);
    expect(user.avatarUrl, isNull);
    expect(user.language, 'vi');
  });
  test('profile fields survive local storage serialization', () {
    final original = UserModel(
      id: 'u1',
      email: 'a@example.com',
      fullName: 'A',
      baseCurrency: 'USD',
      emailVerified: true,
      avatarUrl: 'https://example.com/avatar.png',
      language: 'en',
    );
    final restored = UserModel.fromJson(original.toJson());
    expect(restored.emailVerified, true);
    expect(restored.avatarUrl, original.avatarUrl);
    expect(restored.language, 'en');
  });
}
