import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_app/core/network/api_client.dart';
import 'package:frontend_app/core/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    ApiClient.onSessionExpired = null;
    await StorageService.clearAuthData();
  });
  tearDown(() => ApiClient.onSessionExpired = null);
  final endpoint = Uri.parse('http://localhost:3000/api/v1/wallets');
  const headers = {'Authorization': 'Bearer access-fixture'};

  test('discards plaintext legacy tokens instead of treating them as secure sessions', () async {
    SharedPreferences.setMockInitialValues({'auth_token': 'legacy-fixture'});
    expect(await StorageService.getToken(), isNull);
    expect(
      (await SharedPreferences.getInstance()).containsKey('auth_token'),
      false,
    );
  });

  test(
    'stores paired credentials in secure storage, never SharedPreferences',
    () async {
      await StorageService.saveSession('access-fixture', 'refresh-fixture');
      expect(await StorageService.getToken(), 'access-fixture');
      expect(await StorageService.getRefreshToken(), 'refresh-fixture');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
      await StorageService.clearAuthData();
      expect(await StorageService.getToken(), isNull);
      expect(await StorageService.getRefreshToken(), isNull);
    },
  );

  test('concurrent expired requests share one refresh and retry with the rotated access token', () async {
    await StorageService.saveSession('access-fixture', 'refresh-fixture');
    var refreshes = 0;
    final client = ApiClient(
      inner: MockClient((request) async {
        expect(request.followRedirects, false);
        if (request.url.path.endsWith('/refresh')) {
          refreshes++;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return http.Response(
            jsonEncode({
              'accessToken': 'rotated-access',
              'refreshToken': 'rotated-refresh',
            }),
            200,
          );
        }
        return http.Response(
          '{}',
          request.headers['Authorization'] == 'Bearer rotated-access'
              ? 200
              : 401,
        );
      }),
    );
    final results = await Future.wait([
      client.get(endpoint, headers: headers),
      client.get(endpoint, headers: headers),
    ]);
    expect(results.every((r) => r.statusCode == 200), true);
    expect(refreshes, 1);
    expect(await StorageService.getRefreshToken(), 'rotated-refresh');
    client.close();
  });

  test('a revoked refresh credential clears local storage and redirects to sign-in', () async {
    await StorageService.saveSession('access-fixture', 'refresh-fixture');
    var expired = false;
    ApiClient.onSessionExpired = () => expired = true;
    final client = ApiClient(
      inner: MockClient(
        (_) async => http.Response('{"message":"expired"}', 401),
      ),
    );
    final response = await client.get(endpoint, headers: headers);
    expect(response.statusCode, 401);
    expect(jsonDecode(response.body)['message'], 'expired');
    expect(await StorageService.getToken(), isNull);
    expect(expired, true);
    client.close();
  });

  test('a failed public login never triggers refresh or bypasses a two-factor challenge', () async {
    await StorageService.saveSession('access-fixture', 'refresh-fixture');
    var requests = 0;
    final client = ApiClient(
      inner: MockClient((_) async {
        requests++;
        return http.Response('{}', 401);
      }),
    );
    await client.post(
      Uri.parse('http://localhost:3000/api/v1/auth/login'),
      body: '{}',
    );
    expect(requests, 1);
    expect(await StorageService.getRefreshToken(), 'refresh-fixture');
    client.close();
  });

  test(
    'temporary refresh outages keep the secure credentials for retry',
    () async {
      await StorageService.saveSession('access-fixture', 'refresh-fixture');
      final client = ApiClient(
        inner: MockClient(
          (request) async => http.Response(
            '{}',
            request.url.path.endsWith('/refresh') ? 503 : 401,
          ),
        ),
      );
      await expectLater(
        client.get(endpoint, headers: headers),
        throwsException,
      );
      expect(await StorageService.getRefreshToken(), 'refresh-fixture');
      client.close();
    },
  );

  test('an in-flight refresh cannot resurrect tokens after logout', () async {
    await StorageService.saveSession('access-fixture', 'refresh-fixture');
    final started = Completer<void>();
    final finish = Completer<http.Response>();
    final client = ApiClient(
      inner: MockClient((request) async {
        if (request.url.path.endsWith('/refresh')) {
          started.complete();
          return finish.future;
        }
        return http.Response('{}', 200);
      }),
    );
    final refresh = client.refresh();
    await started.future;
    await client.logout();
    finish.complete(
      http.Response(
        jsonEncode({
          'accessToken': 'late-access',
          'refreshToken': 'late-refresh',
        }),
        200,
      ),
    );
    expect(await refresh, false);
    expect(await StorageService.getToken(), isNull);
    client.close();
  });

  test('a queued financial request is aborted if the account changes before it is sent', () async {
    await StorageService.saveSession(
      'account-one-access',
      'account-one-refresh',
    );
    var requests = 0;
    final client = ApiClient(
      inner: MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      }),
    );
    final request = http.StreamedRequest('POST', endpoint)
      ..headers.addAll(headers);
    final pending = client.send(request);
    final assertion = expectLater(pending, throwsStateError);
    await StorageService.saveSession(
      'account-two-access',
      'account-two-refresh',
    );
    await request.sink.close();
    await assertion;
    expect(requests, 0);
    client.close();
  });

  test(
    'an old financial request is never retried under a different account',
    () async {
      await StorageService.saveSession(
        'account-one-access',
        'account-one-refresh',
      );
      final started = Completer<void>();
      final finish = Completer<http.Response>();
      var requests = 0;
      final client = ApiClient(
        inner: MockClient((_) async {
          requests++;
          started.complete();
          return finish.future;
        }),
      );
      final pending = client.get(endpoint, headers: headers);
      await started.future;
      await StorageService.saveSession(
        'account-two-access',
        'account-two-refresh',
      );
      final assertion = expectLater(pending, throwsStateError);
      finish.complete(http.Response('{}', 401));
      await assertion;
      expect(requests, 1);
      expect(await StorageService.getToken(), 'account-two-access');
      client.close();
    },
  );
}
