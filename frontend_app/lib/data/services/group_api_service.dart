import 'dart:convert';
import 'dart:math';

import '../../core/constants/api_constants.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_headers.dart';
import '../../core/services/storage_service.dart';

class GroupApiException implements Exception {
  final String message;
  final int status;
  GroupApiException(this.message, this.status);
  @override
  String toString() => message;
}

class GroupApiService {
  static String requestId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static Future<dynamic> request(
    String route, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    final token = await StorageService.getToken();
    if (token == null) throw GroupApiException('Vui lòng đăng nhập lại', 401);
    final uri = Uri.parse(
      '${ApiConstants.baseUrl}/groups${route.isEmpty ? '' : '/$route'}',
    );
    final headers = ApiHeaders.auth(token);
    final response = switch (method) {
      'POST' => await ApiClient.shared.post(
        uri,
        headers: headers,
        body: jsonEncode(body ?? {}),
      ),
      'PUT' => await ApiClient.shared.put(
        uri,
        headers: headers,
        body: jsonEncode(body ?? {}),
      ),
      'PATCH' => await ApiClient.shared.patch(
        uri,
        headers: headers,
        body: jsonEncode(body ?? {}),
      ),
      'DELETE' => await ApiClient.shared.delete(uri, headers: headers),
      _ => await ApiClient.shared.get(uri, headers: headers),
    };
    dynamic data;
    try {
      data = jsonDecode(response.body);
    } catch (_) {
      throw Exception('Máy chủ chưa xác nhận. Vui lòng thử lại.');
    }
    if (response.statusCode >= 400) {
      final message = data is Map ? data['message'] : null;
      throw GroupApiException(
        message is List
            ? message.join(', ')
            : '${message ?? 'Không thể cập nhật nhóm'}',
        response.statusCode,
      );
    }
    return data;
  }
}
