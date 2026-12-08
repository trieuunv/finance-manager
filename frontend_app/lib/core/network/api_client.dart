import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../constants/api_constants.dart';
import '../services/storage_service.dart';
import 'app_failure.dart';
import '../services/finance_changes.dart';
import 'platform_client.dart'
    if (dart.library.js_interop) 'platform_client_web.dart';

class ApiClient extends http.BaseClient {
  ApiClient({
    http.Client? inner,
    this.requestTimeout = const Duration(seconds: 30),
  }) : _inner = inner ?? createPlatformClient();
  final http.Client _inner;
  final Duration requestTimeout;
  static ApiClient shared = ApiClient();
  static VoidCallback? onSessionExpired;
  Future<bool>? _refreshing;

  static Map<String, String> get clientHeaders => {
    'Content-Type': 'application/json',
    'X-Device-Name': kIsWeb
        ? 'Web browser'
        : 'Finance Manager (${defaultTargetPlatform.name})',
  };

  Future<bool> restoreSession() async =>
      await StorageService.getToken() != null || await refresh();

  Future<bool> refresh() async {
    if (_refreshing != null) return _refreshing!;
    final pending = _refresh();
    _refreshing = pending;
    try {
      return await pending;
    } finally {
      _refreshing = null;
    }
  }

  Future<bool> _refresh() async {
    final generation = StorageService.generation;
    final token = await StorageService.getRefreshToken();
    if (!kIsWeb && token == null) return false;
    final response = await _authPost('refresh', {'refreshToken': ?token});
    if (generation != StorageService.generation) return false;
    if (response.statusCode == 401 || response.statusCode == 403) {
      await StorageService.clearAuthData();
      onSessionExpired?.call();
      return false;
    }
    if (response.statusCode != 200) {
      throw Exception('Không thể làm mới phiên. Vui lòng thử lại sau.');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return StorageService.saveSession(
      data['accessToken'] as String,
      data['refreshToken'] as String?,
      expectedGeneration: generation,
    );
  }

  Future<http.Response> _authPost(
    String route,
    Map<String, dynamic> data,
  ) async {
    final request =
        http.Request('POST', Uri.parse('${ApiConstants.baseUrl}/auth/$route'))
          ..followRedirects = false
          ..headers.addAll(clientHeaders)
          ..body = jsonEncode(data);
    return http.Response.fromStream(await _sendBounded(request));
  }

  Future<http.StreamedResponse> _sendBounded(http.BaseRequest request) async {
    try {
      // Buffer within the deadline too: receiving headers alone is not completion.
      final response = await (() async {
        final streamed = await _inner.send(request);
        final bytes = await streamed.stream.toBytes();
        return http.StreamedResponse(
          Stream.value(bytes),
          streamed.statusCode,
          headers: streamed.headers,
          reasonPhrase: streamed.reasonPhrase,
          request: request,
        );
      })().timeout(requestTimeout);
      if (response.statusCode >= 500) {
        throw const AppFailure(FailureKind.server);
      }
      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          !['GET', 'HEAD', 'OPTIONS'].contains(request.method) &&
          !request.url.path.contains('/transactions/saved-searches') &&
          (RegExp(
            r'/(wallets|transactions|budgets|data|savings-goals|debts-loans|recurring-transactions)(/|$)',
              ).hasMatch(request.url.path) ||
              request.url.path.endsWith('/auth/me'))) {
        FinanceChanges.publish();
      }
      return response;
    } on TimeoutException {
      throw const AppFailure(FailureKind.timeout);
    } on http.ClientException {
      throw const AppFailure(FailureKind.network);
    }
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final generation = StorageService.generation;
    final bytes = await request.finalize().toBytes();
    final headers = {...clientHeaders, ...request.headers};
    final authenticated = headers.keys.any(
      (key) => key.toLowerCase() == 'authorization',
    );
    String? sentToken;
    Future<http.StreamedResponse> attempt() async {
      if (authenticated) {
        if (generation != StorageService.generation) {
          throw StateError('Session changed. Please try again.');
        }
        headers.removeWhere((key, _) => key.toLowerCase() == 'authorization');
        sentToken = await StorageService.getToken();
        if (generation != StorageService.generation) {
          throw StateError('Session changed. Please try again.');
        }
        if (sentToken != null) headers['Authorization'] = 'Bearer $sentToken';
      }
      final copy = http.Request(request.method, request.url)
        ..followRedirects = false
        ..headers.addAll(headers)
        ..bodyBytes = bytes;
      return _sendBounded(copy);
    }

    final response = await attempt();
    if (response.statusCode != 401 || !authenticated) return response;
    final errorBytes = await response.stream.toBytes();
    if (generation != StorageService.generation) {
      throw StateError('Session changed. Please try again.');
    }
    final current = await StorageService.getToken();
    if ((current != null && current != sentToken) || await refresh()) {
      final retried = await attempt();
      if (retried.statusCode == 401) {
        await StorageService.clearAuthData();
        onSessionExpired?.call();
      }
      return retried;
    }
    return http.StreamedResponse(
      Stream.value(errorBytes),
      response.statusCode,
      headers: response.headers,
    );
  }

  Future<bool> logout() async {
    final token = await StorageService.getRefreshToken();
    await StorageService.clearAuthData();
    try {
      final response = await _authPost('logout', {'refreshToken': ?token});
      return response.statusCode == 200 || response.statusCode == 401;
    } catch (_) {
      return false;
    }
  }

  @override
  void close() => _inner.close();
}
