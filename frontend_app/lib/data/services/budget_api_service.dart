import 'dart:convert';

import '../../core/network/api_client.dart';
import '../../core/constants/api_constants.dart';
import '../../core/network/api_headers.dart';
import '../models/budget_model.dart';

class BudgetApiService {
  static Future<List<BudgetModel>> getBudgets({
    required String token,
    int? month,
    int? year,
  }) async {
    final queryParams = <String, String>{};
    if (month != null) queryParams['month'] = month.toString();
    if (year != null) queryParams['year'] = year.toString();

    final uri = Uri.parse(ApiConstants.budgets)
        .replace(queryParameters: queryParams);

    final response = await ApiClient.shared.get(
      uri,
      headers: ApiHeaders.auth(token),
    );

    final resData = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return (resData['data'] as List)
          .map((i) => BudgetModel.fromJson(i))
          .toList();
    } else {
      throw Exception(
        resData['message'] ?? 'Không thể tải danh sách ngân sách',
      );
    }
  }

  static Future<BudgetModel> createOrUpdateBudget({
    required String token,
    String? categoryId,
    required double amount,
    required int month,
    required int year,
  }) async {
    final response = await ApiClient.shared.post(
      Uri.parse(ApiConstants.budgets),
      headers: ApiHeaders.auth(token),
      body: jsonEncode({
        'categoryId': categoryId,
        'amount': amount,
        'month': month,
        'year': year,
      }),
    );

    final resData = jsonDecode(response.body);
    if (response.statusCode == 201 || response.statusCode == 200) {
      return BudgetModel.fromJson(resData['data']);
    } else {
      throw Exception(resData['message'] ?? 'Không thể thiết lập ngân sách');
    }
  }

  static Future<void> deleteBudget(String token, String id) async {
    final response = await ApiClient.shared.delete(
      Uri.parse('${ApiConstants.budgets}/$id'),
      headers: ApiHeaders.auth(token),
    );

    if (response.statusCode != 200) {
      final resData = jsonDecode(response.body);
      throw Exception(resData['message'] ?? 'Không thể xóa ngân sách');
    }
  }
}
