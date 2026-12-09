import 'dart:convert';

import '../../core/constants/api_constants.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_headers.dart';
import '../models/split_bill_model.dart';

class SplitBillApiService {
  static Future<List<SplitBillModel>> getBills(String token) async {
    final response = await ApiClient.shared.get(
      Uri.parse(ApiConstants.splitBills),
      headers: ApiHeaders.auth(token),
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw Exception(body['message'] ?? 'Could not load split bills');
    }
    return (body['data'] as List)
        .map((item) => SplitBillModel.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  static Future<void> create({
    required String token,
    required String title,
    required double totalAmount,
    required List<Map<String, dynamic>> participants,
    required bool includeMe,
    String? walletId,
  }) async {
    final response = await ApiClient.shared.post(
      Uri.parse(ApiConstants.splitBills),
      headers: ApiHeaders.auth(token),
      body: jsonEncode({
        'title': title,
        'totalAmount': totalAmount,
        'participants': participants,
        'includeMe': includeMe,
        if (walletId != null) 'walletId': walletId,
      }),
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 201 && response.statusCode != 200) {
      throw Exception(body['message'] ?? 'Could not create split bill');
    }
  }

  static Future<void> settle({
    required String token,
    required String billId,
    required String shareId,
    required String walletId,
    double? amount,
  }) async {
    final response = await ApiClient.shared.post(
      Uri.parse('${ApiConstants.splitBills}/$billId/shares/$shareId/settle'),
      headers: ApiHeaders.auth(token),
      body: jsonEncode({'walletId': walletId, if (amount != null) 'amount': amount}),
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 201 && response.statusCode != 200) {
      throw Exception(body['message'] ?? 'Could not record payment');
    }
  }
}
