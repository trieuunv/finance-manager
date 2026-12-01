import 'dart:convert';
import '../../core/constants/api_constants.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_headers.dart';
import '../../core/services/storage_service.dart';

class NotificationApiService {
  static Future<dynamic> request(String route, {String method = 'GET', Map<String, dynamic>? body}) async {
    final token = await StorageService.getToken();
    if (token == null) throw Exception('Vui lòng đăng nhập lại');
    final uri = Uri.parse('${ApiConstants.baseUrl}/notifications/$route');
    final headers = ApiHeaders.auth(token);
    final response = switch (method) {
      'POST' => await ApiClient.shared.post(uri, headers: headers, body: jsonEncode(body ?? {})),
      'PUT' => await ApiClient.shared.put(uri, headers: headers, body: jsonEncode(body ?? {})),
      'PATCH' => await ApiClient.shared.patch(uri, headers: headers, body: jsonEncode(body ?? {})),
      'DELETE' => await ApiClient.shared.delete(uri, headers: headers),
      _ => await ApiClient.shared.get(uri, headers: headers),
    };
    final data = jsonDecode(response.body);
    if (response.statusCode >= 400) {
      final message = data is Map ? data['message'] : null;
      throw Exception(message is List ? message.join(', ') : message ?? 'Không thể đồng bộ thông báo');
    }
    return data;
  }
}
