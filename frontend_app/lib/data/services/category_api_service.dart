import 'dart:convert';

import '../../core/network/api_client.dart';
import '../../core/constants/api_constants.dart';
import '../../core/network/api_headers.dart';
import '../models/category_model.dart';

class CategoryApiService {
  static Future<List<CategoryModel>> getCategories(
    String token, {
    bool includeArchived = false,
  }) async {
    final response = await ApiClient.shared.get(
      Uri.parse(
        '${ApiConstants.categories}${includeArchived ? '?includeArchived=true' : ''}',
      ),
      headers: ApiHeaders.auth(token),
    );

    final resData = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return (resData['data'] as List)
          .map((i) => CategoryModel.fromJson(i))
          .toList();
    } else {
      throw Exception(resData['message'] ?? 'Không thể lấy danh sách danh mục');
    }
  }

  static Future<CategoryModel> updateCategory({
    required String token,
    required String id,
    Map<String, dynamic> changes = const {},
  }) async {
    final response = await ApiClient.shared.patch(
      Uri.parse('${ApiConstants.categories}/$id'),
      headers: ApiHeaders.auth(token),
      body: jsonEncode(changes),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) return CategoryModel.fromJson(data['data']);
    throw Exception(data['message'] ?? 'Không thể cập nhật danh mục');
  }

  static Future<CategoryModel> createCategory({
    required String token,
    required String name,
    required String icon,
    required String color,
    required String type,
    String? parentId,
  }) async {
    final response = await ApiClient.shared.post(
      Uri.parse(ApiConstants.categories),
      headers: ApiHeaders.auth(token),
      body: jsonEncode({
        'name': name,
        'icon': icon,
        'color': color,
        'type': type,
        'parentId': parentId,
      }),
    );

    final resData = jsonDecode(response.body);
    if (response.statusCode == 201 || response.statusCode == 200) {
      return CategoryModel.fromJson(resData['data']);
    } else {
      throw Exception(resData['message'] ?? 'Không thể tạo danh mục');
    }
  }

  static Future<void> deleteCategory(String token, String id) async {
    final response = await ApiClient.shared.delete(
      Uri.parse('${ApiConstants.categories}/$id'),
      headers: ApiHeaders.auth(token),
    );

    if (response.statusCode != 200) {
      final resData = jsonDecode(response.body);
      throw Exception(resData['message'] ?? 'Không thể xóa danh mục');
    }
  }
}
