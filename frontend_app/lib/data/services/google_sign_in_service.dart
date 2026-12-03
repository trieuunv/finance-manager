import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

class GoogleSignInService {
  GoogleSignInService._();

  static final GoogleSignIn instance = GoogleSignIn.instance;
  static const _webClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');
  static const _iosClientId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');
  static Future<void>? _initialization;

  static Future<void> initialize() => _initialization ??= instance.initialize(
    clientId: kIsWeb
        ? (_webClientId.isEmpty ? null : _webClientId)
        : ((defaultTargetPlatform == TargetPlatform.iOS ||
                      defaultTargetPlatform == TargetPlatform.macOS) &&
                  _iosClientId.isNotEmpty
              ? _iosClientId
              : null),
    serverClientId: _webClientId.isEmpty ? null : _webClientId,
  );

  static Future<String> authenticate() async {
    await initialize();
    if (!instance.supportsAuthenticate()) {
      throw UnsupportedError(
        'Trên web, hãy dùng nút Google được Google cung cấp.',
      );
    }
    return _token(await instance.authenticate());
  }

  static String _token(GoogleSignInAccount account) {
    final token = account.authentication.idToken;
    if (token == null || token.isEmpty) {
      throw StateError(
        'Google không trả về ID token. Hãy kiểm tra cấu hình OAuth client.',
      );
    }
    return token;
  }

  static String? tokenFromEvent(GoogleSignInAuthenticationEvent event) =>
      event is GoogleSignInAuthenticationEventSignIn
      ? _token(event.user)
      : null;
}
