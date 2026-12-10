import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_app/core/network/api_client.dart';
import 'package:frontend_app/core/services/amount_privacy.dart';
import 'package:frontend_app/core/services/app_preferences.dart';
import 'package:frontend_app/core/services/storage_service.dart';
import 'package:frontend_app/core/theme/app_theme.dart';
import 'package:frontend_app/presentation/tabs/budgets_tab.dart';
import 'package:frontend_app/presentation/tabs/transactions_tab.dart';

Widget wrapApp(Widget body) => MaterialApp(
  theme: appTheme(Brightness.light),
  locale: const Locale('vi'),
  supportedLocales: const [Locale('vi'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  builder: (_, child) => AmountPrivacyScope(child: child!),
  home: Scaffold(body: body),
);

http.Response jsonResponse(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<void> pumpLoaded(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await StorageService.saveSession('fixture-access', 'fixture-refresh');
    await AppPreferences.shared.load();
    AmountPrivacy.hidden.value = false;
  });

  testWidgets(
    'BudgetsTab add dialog defaults to an expense category, validates amount, and submits categoryId',
    (tester) async {
      Map<String, dynamic>? postedBody;
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          if (request.url.path.endsWith('/budgets') &&
              request.method == 'POST') {
            postedBody = jsonDecode(request.body) as Map<String, dynamic>;
            return jsonResponse({
              'data': {
                'id': 'b1',
                'userId': 'u1',
                'categoryId': postedBody!['categoryId'],
                'amount': postedBody!['amount'],
                'month': postedBody!['month'],
                'year': postedBody!['year'],
                'spent': 0,
                'remaining': postedBody!['amount'],
                'percentage': 0,
                'status': 'OK',
                'currency': 'VND',
                'isComplete': true,
                'missingRates': [],
              },
            }, 201);
          }
          if (request.url.path.endsWith('/categories')) {
            return jsonResponse({
              'data': [
                {
                  'id': 'cat-food',
                  'name': 'Ăn uống',
                  'type': 'EXPENSE',
                  'icon': 'restaurant',
                  'color': '#EF4444',
                  'isDefault': true,
                  'subCategories': [
                    {
                      'id': 'cat-lunch',
                      'name': 'Ăn trưa',
                      'type': 'EXPENSE',
                      'icon': 'lunch_dining',
                      'color': '#F87171',
                      'isDefault': true,
                      'subCategories': [],
                    },
                  ],
                },
              ],
            });
          }
          return jsonResponse({'data': []});
        }),
      );
      addTearDown(ApiClient.shared.close);

      await tester.pumpWidget(wrapApp(const BudgetsTab()));
      await pumpLoaded(tester);

      await tester.tap(find.text('Đặt Ngân Sách'));
      await tester.pumpAndSettle();

      // Default must not offer the invalid null all-categories option.
      expect(find.text('Tổng Hạn Mức Tất Cả Danh Mục'), findsNothing);
      expect(find.text('Ăn uống'), findsOneWidget);

      // Submitting empty/invalid amount shows inline validation instead of returning silently.
      await tester.tap(find.text('Lưu Ngân Sách'));
      await tester.pumpAndSettle();
      expect(find.text('Số tiền không hợp lệ'), findsOneWidget);
      expect(postedBody, isNull);

      await tester.enterText(find.byType(TextFormField), '500000');
      await tester.tap(find.text('Lưu Ngân Sách'));
      await pumpLoaded(tester);

      expect(postedBody, isNotNull);
      expect(postedBody!['categoryId'], 'cat-food');
      expect(postedBody!['amount'], 500000);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TransactionsTab edit transfer switches destination wallet when source matches it',
    (tester) async {
      Map<String, dynamic>? patchedBody;
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          if (request.url.path.endsWith('/wallets')) {
            return jsonResponse({
              'data': [
                {
                  'id': 'w1',
                  'userId': 'u1',
                  'name': 'Tiền mặt',
                  'type': 'CASH',
                  'balance': 1000000,
                  'currency': 'VND',
                  'isExcludedFromTotal': false,
                },
                {
                  'id': 'w2',
                  'userId': 'u1',
                  'name': 'Ngân hàng',
                  'type': 'BANK',
                  'balance': 2000000,
                  'currency': 'VND',
                  'isExcludedFromTotal': false,
                },
              ],
              'netWorth': 3000000,
              'baseCurrency': 'VND',
              'missingRates': [],
            });
          }
          if (request.url.path.endsWith('/transactions') &&
              request.method == 'GET') {
            return jsonResponse({
              'data': [
                {
                  'id': 'tx1',
                  'userId': 'u1',
                  'walletId': 'w1',
                  'destinationWalletId': 'w2',
                  'amount': 100000,
                  'transferFee': 0,
                  'type': 'TRANSFER',
                  'transactionDate': '2026-12-09T10:00:00.000Z',
                  'note': 'Chuyển thử',
                  'wallet': {
                    'id': 'w1',
                    'userId': 'u1',
                    'name': 'Tiền mặt',
                    'type': 'CASH',
                    'balance': 1000000,
                    'currency': 'VND',
                  },
                  'tags': [],
                },
              ],
            });
          }
          if (request.url.path.endsWith('/transactions/tx1') &&
              request.method == 'PATCH') {
            patchedBody = jsonDecode(request.body) as Map<String, dynamic>;
            return jsonResponse({'data': {}});
          }
          return jsonResponse({'data': []});
        }),
      );
      addTearDown(ApiClient.shared.close);

      await tester.pumpWidget(wrapApp(const TransactionsTab()));
      await pumpLoaded(tester);

      await tester.tap(find.text('Chuyển tiền nội bộ'));
      await pumpLoaded(tester);

      await tester.scrollUntilVisible(
        find.text('Chỉnh sửa giao dịch'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(find.text('Chỉnh sửa giao dịch'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chỉnh sửa giao dịch'));
      await pumpLoaded(tester);

      // Change source wallet from Tiền mặt (w1) to Ngân hàng (w2), matching initial destination.
      await tester.tap(find.text('Tiền mặt (VND)').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ngân hàng (VND)').last);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('Lưu thay đổi'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(find.text('Lưu thay đổi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thay đổi'));
      await pumpLoaded(tester);

      expect(patchedBody, isNotNull);
      expect(patchedBody!['walletId'], 'w2');
      expect(patchedBody!['destinationWalletId'], 'w1');
      expect(tester.takeException(), isNull);
    },
  );
}
