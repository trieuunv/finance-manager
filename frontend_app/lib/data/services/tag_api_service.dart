import 'dart:convert';

import '../../core/constants/api_constants.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_headers.dart';
import '../models/tag_model.dart';

class TagApiService {
  static Future<List<TagModel>> getTags(String token) async {
    final response = await ApiClient.shared.get(
      Uri.parse(ApiConstants.tags),
      headers: ApiHeaders.auth(token),
    );
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Không thể tải danh sách nhãn');
    }
    return (data['data'] as List)
        .map((item) => TagModel.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  static Future<TagModel> create({
    required String token,
    required String name,
    required String color,
  }) async {
    final response = await ApiClient.shared.post(
      Uri.parse(ApiConstants.tags),
      headers: ApiHeaders.auth(token),
      body: jsonEncode({'name': name, 'color': color}),
    );
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 201 && response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Không thể tạo nhãn');
    }
    return TagModel.fromJson(data['data'] as Map<String, dynamic>);
  }

  static Future<TagModel> update({
    required String token,
    required String id,
    required String name,
    required String color,
  }) async {
    final response = await ApiClient.shared.put(
      Uri.parse('${ApiConstants.tags}/$id'),
      headers: ApiHeaders.auth(token),
      body: jsonEncode({'name': name, 'color': color}),
    );
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Không thể cập nhật nhãn');
    }
    return TagModel.fromJson(data['data'] as Map<String, dynamic>);
  }

  static Future<void> delete({
    required String token,
    required String id,
  }) async {
    final response = await ApiClient.shared.delete(
      Uri.parse('${ApiConstants.tags}/$id'),
      headers: ApiHeaders.auth(token),
    );
    if (response.statusCode != 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      throw Exception(data['message'] ?? 'Không thể xóa nhãn');
    }
  }
}
