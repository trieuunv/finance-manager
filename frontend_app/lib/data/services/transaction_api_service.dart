import 'dart:convert';

import '../../core/network/api_client.dart';
import '../../core/constants/api_constants.dart';
import '../../core/network/api_headers.dart';
import '../models/transaction_model.dart';
import '../models/transaction_filters.dart';

class TransactionCreateResult {
  final TransactionModel transaction;
  final double updatedWalletBalance;
  final BudgetAlertInfo budgetAlert;

  TransactionCreateResult({
    required this.transaction,
    required this.updatedWalletBalance,
    required this.budgetAlert,
  });
}

class TransactionApiService {
  static Future<TransactionModel> getTransaction({
    required String token,
    required String id,
  }) async {
    final response = await ApiClient.shared.get(
      Uri.parse('${ApiConstants.transactions}/$id'),
      headers: ApiHeaders.auth(token),
    );
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Không thể tải chi tiết giao dịch');
    }
    return TransactionModel.fromJson(data['data'] as Map<String, dynamic>);
  }

  static Future<List<TransactionModel>> getTransactions({
    required String token,
    String? startDate,
    String? endDate,
    String? walletId,
    String? categoryId,
    String? type,
    String? search,
    int? limit,
    TransactionFilters? filters,
  }) async {
    final queryParams = filters?.toQuery() ?? <String, String>{};
    if (startDate != null && startDate.isNotEmpty) {
      queryParams['startDate'] = startDate;
    }
    if (endDate != null && endDate.isNotEmpty) queryParams['endDate'] = endDate;
    if (walletId != null && walletId.isNotEmpty) {
      queryParams['walletId'] = walletId;
    }
    if (categoryId != null && categoryId.isNotEmpty) {
      queryParams['categoryId'] = categoryId;
    }
    if (type != null && type.isNotEmpty) queryParams['type'] = type;
    if (search != null && search.isNotEmpty) queryParams['search'] = search;
    if (limit != null) queryParams['limit'] = limit.toString();

    final uri = Uri.parse(ApiConstants.transactions)
        .replace(queryParameters: queryParams);

    final response = await ApiClient.shared.get(
      uri,
      headers: ApiHeaders.auth(token),
    );

    final resData = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return (resData['data'] as List)
          .map((i) => TransactionModel.fromJson(i))
          .toList();
    } else {
      throw Exception(
        resData['message'] ?? 'Không thể tải danh sách giao dịch',
      );
    }
  }

  static Future<TransactionCreateResult> createTransaction({
    required String token,
    required String walletId,
    String? categoryId,
    required double amount,
    required String type, // EXPENSE, INCOME, TRANSFER
    String? fromWalletId,
    String? toWalletId,
    DateTime? transactionDate,
    String? note,
    List<String> tagIds = const [],
  }) async {
    final response = await ApiClient.shared.post(
      Uri.parse(ApiConstants.transactions),
      headers: ApiHeaders.auth(token),
      body: jsonEncode({
        'walletId': walletId,
        'categoryId': categoryId,
        'amount': amount,
        'type': type,
        'fromWalletId': fromWalletId,
        'toWalletId': toWalletId,
        'transactionDate': (transactionDate ?? DateTime.now())
            .toIso8601String(),
        'note': note,
        'tagIds': tagIds,
      }),
    );

    final resData = jsonDecode(response.body);
    if (response.statusCode == 201 || response.statusCode == 200) {
      final data = resData['data'];
      return TransactionCreateResult(
        transaction: TransactionModel.fromJson(data['transaction']),
        updatedWalletBalance:
            (data['updatedWalletBalance'] as num?)?.toDouble() ?? 0.0,
        budgetAlert: BudgetAlertInfo.fromJson(data['budgetAlert'] ?? {}),
      );
    } else {
      throw Exception(resData['message'] ?? 'Không thể tạo giao dịch mới');
    }
  }

  static Future<void> deleteTransaction(String token, String id) async {
    final response = await ApiClient.shared.delete(
      Uri.parse('${ApiConstants.transactions}/$id'),
      headers: ApiHeaders.auth(token),
    );

    if (response.statusCode != 200) {
      final resData = jsonDecode(response.body);
      throw Exception(resData['message'] ?? 'Không thể xóa giao dịch');
    }
  }

  static Future<void> updateTransfer({
    required String token,
    required String id,
    required String sourceWalletId,
    required String destinationWalletId,
    required double amount,
    double? transferFee,
    required DateTime transactionDate,
    String? note,
    List<String>? tagIds,
  }) async {
    final response = await ApiClient.shared.patch(
      Uri.parse('${ApiConstants.transactions}/$id'),
      headers: ApiHeaders.auth(token),
      body: jsonEncode({
        'walletId': sourceWalletId,
        'destinationWalletId': destinationWalletId,
        'amount': amount,
        if (transferFee != null) 'transferFee': transferFee,
        'transactionDate': transactionDate.toIso8601String(),
        'note': note,
        if (tagIds != null) 'tagIds': tagIds,
      }),
    );
    if (response.statusCode != 200) {
      final data = jsonDecode(response.body);
      throw Exception(
        data['message'] ?? 'Không thể cập nhật giao dịch chuyển tiền',
      );
    }
  }

  static Future<void> updateTransaction({
    required String token,
    required String id,
    required String walletId,
    required String? categoryId,
    required double amount,
    required String type,
    required DateTime transactionDate,
    required String? note,
    required List<String> tagIds,
  }) async {
    final response = await ApiClient.shared.patch(
      Uri.parse('${ApiConstants.transactions}/$id'),
      headers: ApiHeaders.auth(token),
      body: jsonEncode({
        'walletId': walletId,
        'categoryId': categoryId,
        'amount': amount,
        'type': type,
        'transactionDate': transactionDate.toIso8601String(),
        'note': note,
        'tagIds': tagIds,
      }),
    );
    if (response.statusCode != 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      throw Exception(data['message'] ?? 'Không thể cập nhật giao dịch');
    }
  }

  static Future<void> updateTransactionTags({
    required String token,
    required String id,
    required List<String> tagIds,
  }) async {
    final response = await ApiClient.shared.patch(
      Uri.parse('${ApiConstants.transactions}/$id'),
      headers: ApiHeaders.auth(token),
      body: jsonEncode({'tagIds': tagIds}),
    );
    if (response.statusCode != 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      throw Exception(data['message'] ?? 'Không thể cập nhật nhãn giao dịch');
    }
  }
}
