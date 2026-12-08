import 'dart:convert';
import 'dart:math';

import '../../core/constants/api_constants.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_headers.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/storage_service.dart';
import '../models/savings_goal_model.dart';

class SavingsGoalApiService {
  // Keep uncertain deposits available for retry when a dialog is reopened.
  static final _pendingDeposits = <String, Map<String, dynamic>>{};
  static int _sessionGeneration = StorageService.generation;
  static Map<String, Map<String, dynamic>> get pendingDeposits {
    if (_sessionGeneration != StorageService.generation) {
      _pendingDeposits.clear();
      _sessionGeneration = StorageService.generation;
    }
    return _pendingDeposits;
  }

  static String requestId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final h = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  static Future<dynamic> request(
    String route, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    final token = await StorageService.getToken();
    if (token == null) throw const AppFailure(FailureKind.authentication);
    final uri = Uri.parse(
      '${ApiConstants.savingsGoals}${route.isEmpty ? '' : '/$route'}',
    );
    final headers = ApiHeaders.auth(token);
    final response = switch (method) {
      'POST' => await ApiClient.shared.post(
        uri,
        headers: headers,
        body: jsonEncode(body),
      ),
      'PUT' => await ApiClient.shared.put(
        uri,
        headers: headers,
        body: jsonEncode(body),
      ),
      'DELETE' => await ApiClient.shared.delete(uri, headers: headers),
      _ => await ApiClient.shared.get(uri, headers: headers),
    };
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400) {
      // A business rejection confirms that this attempt was not applied.
      if (route.endsWith('/deposit') &&
          response.statusCode != 409 &&
          response.statusCode < 500) {
        pendingDeposits.remove(route.split('/').first);
      }
      final message = data['message'];
      throw AppFailure(
        FailureKind.validation,
        detail: message is List ? message.join(', ') : '$message',
      );
    }
    return data['data'];
  }

  static Future<List<SavingsGoal>> list() async => ((await request('')) as List)
      .map((row) => SavingsGoal.fromJson(Map<String, dynamic>.from(row)))
      .toList();

  static Future<SavingsGoal> detail(String id) async =>
      SavingsGoal.fromJson(Map<String, dynamic>.from(await request(id)));
}
