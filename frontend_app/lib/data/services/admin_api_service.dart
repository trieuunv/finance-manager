import 'dart:convert';

import '../../core/constants/api_constants.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_headers.dart';
import '../../core/services/finance_changes.dart';
import '../../core/services/storage_service.dart';
import '../models/admin_models.dart';
import '../models/admin_monitoring_models.dart';
import '../models/category_model.dart';

class AdminApiException implements Exception {
  final int status;
  final String message;
  const AdminApiException(this.status, this.message);
  bool get accessError => status == 401 || status == 403;
  @override
  String toString() => message;
}

class AdminApiService {
  static Future<Map<String, dynamic>> request(
    String path, {
    String method = 'GET',
    Map<String, String?> query = const {},
    Map<String, dynamic>? body,
  }) async {
    final generation = StorageService.generation;
    final token = await StorageService.getToken();
    if (generation != StorageService.generation) {
      throw const AdminApiException(401, 'Vui lòng đăng nhập lại');
    }
    if (token == null) {
      throw const AdminApiException(401, 'Vui lòng đăng nhập lại');
    }
    final params = <String, String>{
      for (final entry in query.entries)
        if (entry.value != null && entry.value!.isNotEmpty)
          entry.key: entry.value!,
    };
    final uri = Uri.parse('${ApiConstants.baseUrl}/$path')
        .replace(queryParameters: params.isEmpty ? null : params);
    final headers = ApiHeaders.auth(token);
    final response = switch (method) {
      'POST' => await ApiClient.shared.post(
        uri,
        headers: headers,
        body: jsonEncode(body ?? {}),
      ),
      'PATCH' => await ApiClient.shared.patch(
        uri,
        headers: headers,
        body: jsonEncode(body ?? {}),
      ),
      _ => await ApiClient.shared.get(uri, headers: headers),
    };
    if (generation != StorageService.generation) {
      throw const AdminApiException(401, 'Vui lòng đăng nhập lại');
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400) {
      final message = json['message'];
      throw AdminApiException(
        response.statusCode,
        message is List
            ? message.join('\n')
            : '${message ?? 'Không thể tải dữ liệu quản trị'}',
      );
    }
    if (method != 'GET' &&
        (path.startsWith('admin/categories') ||
            path == 'admin/exchange-rates' ||
            path == 'exchange-rates')) {
      FinanceChanges.publish();
    }
    return json;
  }

  static Future<AdminIdentity> me() async => AdminIdentity.fromJson(
    (await request('admin/me'))['data'] as Map<String, dynamic>,
  );
  static Future<AdminMonitoringSummary> monitoring(int days) async =>
      AdminMonitoringSummary.fromJson(
        (await request('admin/monitoring', query: {'days': '$days'}))['data']
            as Map<String, dynamic>,
      );

  static Future<AdminPage<AdminRun>> monitoringRuns({
    int page = 1,
    int days = 7,
    String? kind,
    String? source,
    String? status,
    bool attention = false,
  }) async => AdminPage.fromJson(
    await request(
      'admin/monitoring/runs',
      query: {
        'page': '$page',
        'days': '$days',
        'kind': kind,
        'source': source,
        'status': status,
        'attention': attention ? 'true' : null,
      },
    ),
    AdminRun.fromJson,
  );

  static Future<AdminPage<AdminRecurringSchedule>> monitoringRecurring({
    int page = 1,
    String? state,
  }) async => AdminPage.fromJson(
    await request(
      'admin/monitoring/recurring',
      query: {'page': '$page', 'state': state},
    ),
    AdminRecurringSchedule.fromJson,
  );

  static Future<AdminPage<AdminDeliveryIssue>> monitoringDeliveries({
    int page = 1,
    int days = 7,
  }) async => AdminPage.fromJson(
    await request(
      'admin/monitoring/deliveries',
      query: {'page': '$page', 'days': '$days'},
    ),
    AdminDeliveryIssue.fromJson,
  );
  static Future<Map<String, int>> overview() async {
    final data =
        (await request('admin/overview'))['data'] as Map<String, dynamic>;
    return data.map((key, value) => MapEntry(key, value as int));
  }

  static Future<AdminOperations> operations(int days) async =>
      AdminOperations.fromJson(
        (await request('admin/operations', query: {'days': '$days'}))['data']
            as Map<String, dynamic>,
      );
  static Future<AdminPage<AdminUser>> users({
    int page = 1,
    String search = '',
    String? role,
    String? status,
    String? verified,
    String sort = 'newest',
  }) async => AdminPage.fromJson(
    await request(
      'admin/users',
      query: {
        'page': '$page',
        'search': search.trim(),
        'role': role,
        'status': status,
        'verified': verified,
        'sort': sort,
      },
    ),
    AdminUser.fromJson,
  );
  static Future<AdminUser> user(String id) async => AdminUser.fromJson(
    (await request('admin/users/${Uri.encodeComponent(id)}'))['data']
        as Map<String, dynamic>,
  );
  static Future<AdminPage<CategoryModel>> categories({
    int page = 1,
    String search = '',
    String? type,
    String? archived,
    bool roots = false,
  }) async => AdminPage.fromJson(
    await request(
      'admin/categories',
      query: {
        'page': '$page',
        'search': search.trim(),
        'type': type,
        'archived': archived,
        if (roots) 'rootOnly': 'true',
      },
    ),
    CategoryModel.fromJson,
  );
  static Future<AdminPage<AdminAuditEntry>> audit({
    int page = 1,
    int limit = 20,
    String? targetType,
    String? targetId,
    String? actorId,
    String? action,
    String? actorRole,
    String? startDate,
    String? endDate,
    String sort = 'newest',
  }) async => AdminPage.fromJson(
    await request(
      'admin/audit-logs',
      query: {
        'page': '$page',
        'limit': '$limit',
        'targetType': targetType,
        'targetId': targetId?.trim(),
        'actorId': actorId?.trim(),
        'action': action,
        'actorRole': actorRole,
        'startDate': startDate,
        'endDate': endDate,
        'sort': sort,
      },
    ),
    AdminAuditEntry.fromJson,
  );
  static Future<AdminPage<AdminRate>> rates({
    int page = 1,
    String? from,
    String? to,
    String? startDate,
    String? endDate,
  }) async => AdminPage.fromJson(
    await request(
      'admin/exchange-rates',
      query: {
        'page': '$page',
        'from': from,
        'to': to,
        'startDate': startDate,
        'endDate': endDate,
      },
    ),
    AdminRate.fromJson,
  );
}
