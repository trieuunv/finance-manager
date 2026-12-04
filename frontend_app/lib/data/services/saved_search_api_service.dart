import 'dart:convert';

import '../../core/constants/api_constants.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_headers.dart';
import '../models/transaction_filters.dart';

class SavedSearchApiService {
  static String get _base => '${ApiConstants.transactions}/saved-searches';

  static Future<List<SavedSearch>> list(String token) async {
    final response = await ApiClient.shared.get(
      Uri.parse(_base),
      headers: ApiHeaders.auth(token),
    );
    final body = jsonDecode(response.body);
    if (response.statusCode != 200) {
      throw Exception(body['message'] ?? 'Không thể tải tìm kiếm đã lưu');
    }
    return (body['data'] as List)
        .map((item) => SavedSearch.fromJson(item))
        .toList();
  }

  static Future<void> save(
    String token,
    String name,
    TransactionFilters filters, {
    String? id,
  }) async {
    final body = jsonEncode({'name': name.trim(), 'filters': filters.toJson()});
    final response = id == null
        ? await ApiClient.shared.post(
            Uri.parse(_base),
            headers: ApiHeaders.auth(token),
            body: body,
          )
        : await ApiClient.shared.patch(
            Uri.parse('$_base/$id'),
            headers: ApiHeaders.auth(token),
            body: body,
          );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw Exception(
        jsonDecode(response.body)['message'] ?? 'Không thể lưu tìm kiếm',
      );
    }
  }

  static Future<void> delete(String token, String id) async {
    final response = await ApiClient.shared.delete(
      Uri.parse('$_base/$id'),
      headers: ApiHeaders.auth(token),
    );
    if (response.statusCode != 200) {
      throw Exception(
        jsonDecode(response.body)['message'] ?? 'Không thể xóa tìm kiếm',
      );
    }
  }
}
