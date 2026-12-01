@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_app/core/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('browser access is memory-only and refresh credentials are never stored by JavaScript', () async {
    SharedPreferences.setMockInitialValues({
      'auth_token': 'legacy-web-fixture',
    });
    await StorageService.saveSession(
      'web-access-fixture',
      'must-not-store-this-refresh',
    );
    expect(await StorageService.getToken(), 'web-access-fixture');
    expect(await StorageService.getRefreshToken(), isNull);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    await StorageService.clearAuthData();
    expect(await StorageService.getToken(), isNull);
  });
}
