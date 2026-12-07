import 'dart:convert';

import '../../core/network/api_client.dart';
import '../../core/constants/api_constants.dart';
import '../../core/network/api_headers.dart';
import '../models/wallet_model.dart';

class WalletFetchResult {
  final List<WalletModel> wallets;
  final double? netWorth;
  final String baseCurrency;
  final List<String> missingRates;

  WalletFetchResult({
    required this.wallets,
    required this.netWorth,
    required this.baseCurrency,
    required this.missingRates,
  });
}

class TransferQuote {
  final double result;
  final double rate;
  final DateTime effectiveDate;
  const TransferQuote({
    required this.result,
    required this.rate,
    required this.effectiveDate,
  });
}

class WalletApiService {
  static Future<WalletFetchResult> getWallets(String token) async {
    final response = await ApiClient.shared.get(
      Uri.parse(ApiConstants.wallets),
      headers: ApiHeaders.auth(token),
    );

    final resData = jsonDecode(response.body);
    if (response.statusCode == 200) {
      final list = (resData['data'] as List)
          .map((i) => WalletModel.fromJson(i))
          .toList();
      final netWorth = (resData['netWorth'] as num?)?.toDouble();
      return WalletFetchResult(
        wallets: list,
        netWorth: netWorth,
        baseCurrency: resData['baseCurrency'] ?? 'VND',
        missingRates:
            (resData['missingRates'] as List?)?.cast<String>() ?? const [],
      );
    } else {
      throw Exception(resData['message'] ?? 'Không thể tải danh sách ví');
    }
  }

  static Future<WalletModel> createWallet({
    required String token,
    required String name,
    required String type,
    required double balance,
    required String currency,
    bool isExcludedFromTotal = false,
  }) async {
    final response = await ApiClient.shared.post(
      Uri.parse(ApiConstants.wallets),
      headers: ApiHeaders.auth(token),
      body: jsonEncode({
        'name': name,
        'type': type,
        'balance': balance,
        'currency': currency,
        'isExcludedFromTotal': isExcludedFromTotal,
      }),
    );

    final resData = jsonDecode(response.body);
    if (response.statusCode == 201 || response.statusCode == 200) {
      return WalletModel.fromJson(resData['data']);
    } else {
      throw Exception(resData['message'] ?? 'Không thể tạo ví mới');
    }
  }

  static Future<WalletModel> updateWallet({
    required String token,
    required String walletId,
    String? name,
    String? type,
    double? balance,
    bool? isExcludedFromTotal,
  }) async {
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name;
    if (type != null) body['type'] = type;
    if (balance != null) body['balance'] = balance;
    if (isExcludedFromTotal != null) {
      body['isExcludedFromTotal'] = isExcludedFromTotal;
    }

    final response = await ApiClient.shared.patch(
      Uri.parse('${ApiConstants.wallets}/$walletId'),
      headers: ApiHeaders.auth(token),
      body: jsonEncode(body),
    );

    final resData = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return WalletModel.fromJson(resData['data']);
    } else {
      throw Exception(resData['message'] ?? 'Không thể cập nhật ví');
    }
  }

  static Future<void> deleteWallet(String token, String walletId) async {
    final response = await ApiClient.shared.delete(
      Uri.parse('${ApiConstants.wallets}/$walletId'),
      headers: ApiHeaders.auth(token),
    );

    if (response.statusCode != 200) {
      final resData = jsonDecode(response.body);
      throw Exception(resData['message'] ?? 'Không thể xóa ví');
    }
  }

  static Future<void> transfer({
    required String token,
    required String fromWalletId,
    required String toWalletId,
    required double amount,
    required double transferFee,
    required String requestId,
    required DateTime transferDate,
    String? note,
    List<String> tagIds = const [],
  }) async {
    final response = await ApiClient.shared.post(
      Uri.parse(ApiConstants.walletTransfer),
      headers: ApiHeaders.auth(token),
      body: jsonEncode({
        'fromWalletId': fromWalletId,
        'toWalletId': toWalletId,
        'amount': amount,
        'transferFee': transferFee,
        'requestId': requestId,
        'transferDate': transferDate.toIso8601String(),
        'note': note,
        'tagIds': tagIds,
      }),
    );

    final resData = jsonDecode(response.body);
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw Exception(resData['message'] ?? 'Chuyển tiền thất bại');
    }
  }

  static Future<TransferQuote> quoteTransfer({
    required String token,
    required double amount,
    required String fromCurrency,
    required String toCurrency,
    required DateTime date,
  }) async {
    final uri = Uri.parse(ApiConstants.exchangeRateConvert).replace(
      queryParameters: {
        'amount': '$amount',
        'from': fromCurrency,
        'to': toCurrency,
        'date': date.toIso8601String(),
      },
    );
    final response = await ApiClient.shared.get(
      uri,
      headers: ApiHeaders.auth(token),
    );
    final body = jsonDecode(response.body);
    if (response.statusCode == 200 && body['data']?['result'] != null) {
      final data = body['data'];
      return TransferQuote(
        result: (data['result'] as num).toDouble(),
        rate: (data['rate'] as num).toDouble(),
        effectiveDate: DateTime.parse(data['effectiveDate']),
      );
    }
    throw Exception(
      body['message'] ?? 'Chưa có tỷ giá $fromCurrency → $toCurrency',
    );
  }
}
