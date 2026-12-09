import 'package:flutter/foundation.dart';

class ApiConstants {
  // Base URL cấu hình tự động phù hợp với môi trường Web, Android Emulator hoặc Desktop/iOS
  static String get baseUrl {
    const configured = String.fromEnvironment('API_BASE_URL');
    final value = configured.isNotEmpty
        ? configured
        : (!kIsWeb && defaultTargetPlatform == TargetPlatform.android
              ? 'http://10.0.2.2:3000/api/v1'
              : 'http://localhost:3000/api/v1');
    if (kReleaseMode && Uri.parse(value).scheme != 'https') {
      throw StateError('Release builds require an HTTPS API_BASE_URL');
    }
    return value;
  }

  // Endpoints Auth
  static String get register => '$baseUrl/auth/register';
  static String get login => '$baseUrl/auth/login';
  static String get forgotPassword => '$baseUrl/auth/forgot-password';
  static String get resetPassword => '$baseUrl/auth/reset-password';
  static String get getMe => '$baseUrl/auth/me';

  // Endpoints Wallets
  static String get wallets => '$baseUrl/wallets';
  static String get walletTransfer => '$baseUrl/wallets/transfer';

  // Endpoints Categories
  static String get categories => '$baseUrl/categories';
  static String get exchangeRateConvert => '$baseUrl/exchange-rates/convert';

  // Endpoints Transactions
  static String get transactions => '$baseUrl/transactions';

  // Endpoints Budgets
  static String get budgets => '$baseUrl/budgets';

  // Endpoints Reports
  static String get reportsSummary => '$baseUrl/reports/summary';
  static String get reportsCashFlow => '$baseUrl/reports/cash-flow';

  // Endpoints Savings Goals
  static String get savingsGoals => '$baseUrl/savings-goals';

  // Endpoints Debts & Loans
  static String get debtsLoans => '$baseUrl/debts-loans';

  // Endpoints Tags
  static String get tags => '$baseUrl/tags';

  // Endpoints Split Bills
  static String get splitBills => '$baseUrl/split-bills';

  // Endpoints Recurring Transactions
  static String get recurringTransactions => '$baseUrl/recurring-transactions';

  // Endpoints OCR
  static String get ocrScanReceipt => '$baseUrl/ocr/scan-receipt';
}
