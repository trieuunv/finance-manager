import 'dart:convert';

import '../../core/constants/api_constants.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_headers.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/storage_service.dart';
import '../models/recurring_schedule_model.dart';
import 'savings_goal_api_service.dart';

class RecurringApiService {
  static final _pending = <String, Map<String, dynamic>>{};
  static int _generation = StorageService.generation;
  static Map<String, Map<String, dynamic>> get pending {
    if (_generation != StorageService.generation) {
      _pending.clear();
      _generation = StorageService.generation;
    }
    return _pending;
  }

  static String requestId() => SavingsGoalApiService.requestId();

  static Future<dynamic> request(
    String route, {
    String method = 'GET',
    Map<String, dynamic>? body,
    String? pendingKey,
    bool envelope = false,
  }) async {
    final generation = StorageService.generation;
    final token = await StorageService.getToken();
    if (token == null || generation != StorageService.generation) {
      throw const AppFailure(FailureKind.authentication);
    }
    final uri = Uri.parse(
      '${ApiConstants.recurringTransactions}${route.isEmpty ? '' : '/$route'}',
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
    if (generation != StorageService.generation) {
      throw const AppFailure(FailureKind.authentication);
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400) {
      final message = data['message'];
      final staleOccurrence =
          response.statusCode == 409 &&
          message == 'Lịch vừa thay đổi; hãy làm mới trước khi thực thi';
      if (pendingKey != null &&
          ([400, 404, 422].contains(response.statusCode) || staleOccurrence)) {
        pending.remove(pendingKey);
      }
      throw AppFailure(
        FailureKind.validation,
        detail: message is List ? message.join(', ') : '$message',
      );
    }
    if (pendingKey != null) pending.remove(pendingKey);
    return envelope ? data : data['data'];
  }

  static Future<List<RecurringSchedule>> list() async =>
      ((await request('')) as List)
          .map(
            (row) => RecurringSchedule.fromJson(Map<String, dynamic>.from(row)),
          )
          .toList();
  static Future<RecurringSchedule> detail(String id) async =>
      RecurringSchedule.fromJson(Map<String, dynamic>.from(await request(id)));
  static Future<Map<String, dynamic>> history(
    String id, {
    String? cursor,
  }) async => Map<String, dynamic>.from(
    await request(
      '$id/executions${cursor == null ? '' : '?cursor=${Uri.encodeQueryComponent(cursor)}'}',
      envelope: true,
    ),
  );
}
