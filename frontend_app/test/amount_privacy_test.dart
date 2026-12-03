import 'package:flutter_localizations/flutter_localizations.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_app/core/network/api_client.dart';
import 'package:frontend_app/core/services/amount_privacy.dart';
import 'package:frontend_app/core/services/storage_service.dart';
import 'package:frontend_app/data/models/user_model.dart';
import 'package:frontend_app/data/models/wallet_model.dart';
import 'package:frontend_app/presentation/tabs/dashboard_tab.dart';
import 'package:frontend_app/presentation/tabs/wallets_tab.dart';
import 'package:frontend_app/presentation/tabs/transactions_tab.dart';
import 'package:frontend_app/presentation/tabs/budgets_tab.dart';
import 'package:frontend_app/presentation/tabs/reports_tab.dart';
import 'package:frontend_app/presentation/widgets/wallet_transfer_modal.dart';
import 'package:frontend_app/presentation/widgets/add_transaction_modal.dart';

Future<void> pumpLoaded(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const amount = 987654321;
  final formatted = NumberFormat('#,###', 'vi_VN').format(amount);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await StorageService.saveSession('fixture-access', 'fixture-refresh');
    await AmountPrivacy.setHidden(false);
    final wallet = {
      'id': 'w1',
      'name': 'Cash fixture',
      'type': 'CASH',
      'balance': amount,
    };
    ApiClient.shared = ApiClient(
      inner: MockClient((request) async {
        final path = request.url.path;
        dynamic data = {'data': []};
        if (path.endsWith('/wallets')) {
          data = {
            'data': [wallet],
            'netWorth': amount,
          };
        }
        if (path.endsWith('/categories')) {
          data = {
            'data': [
              {'id': 'c1', 'name': 'Food', 'type': 'EXPENSE'},
            ],
          };
        }
        if (path.endsWith('/budgets')) {
          data = {
            'data': [
              {
                'id': 'b1',
                'amount': amount,
                'spent': amount,
                'remaining': amount,
                'percentage': 50.0,
                'status': 'NORMAL',
              },
            ],
          };
        }
        if (path.endsWith('/transactions')) {
          data = {
            'data': [
              {
                'id': 't1',
                'walletId': 'w1',
                'wallet': wallet,
                'amount': amount,
                'type': 'EXPENSE',
                'transactionDate': DateTime.now().toIso8601String(),
              },
            ],
          };
        }
        if (path.endsWith('/summary')) {
          data = {
            'data': {
              'totalIncome': amount,
              'totalExpense': amount,
              'netSavings': amount,
              'categoryBreakdown': [
                {
                  'categoryName': 'Food',
                  'totalAmount': amount,
                  'percentage': 100.0,
                },
              ],
            },
          };
        }
        return http.Response(jsonEncode(data), 200);
      }),
    );
  });
  tearDown(() {
    ApiClient.shared.close();
    AmountPrivacy.hidden.value = false;
  });

  test('the privacy preference persists on the device', () async {
    await AmountPrivacy.setHidden(true);
    AmountPrivacy.hidden.value = false;
    await AmountPrivacy.load();
    expect(AmountPrivacy.hidden.value, true);
    expect(
      AmountPrivacy.format(NumberFormat('#,###'), amount),
      AmountPrivacy.mask,
    );
  });

  final screens = <String, Widget Function()>{
    'dashboard': () => DashboardTab(
      user: UserModel(
        id: 'u1',
        email: 'fixture@example.com',
        fullName: 'Fixture',
        baseCurrency: 'VND',
      ),
      onOpenAddTransaction: () {},
    ),
    'wallets': () => const WalletsTab(),
    'transactions': () => const TransactionsTab(),
    'budgets': () => const BudgetsTab(),
    'reports': () => const ReportsTab(),
  };
  for (final entry in screens.entries) {
    testWidgets(
      '${entry.key} hides amounts immediately and restores them when toggled',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('vi'),
            supportedLocales: const [Locale('vi'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (_, child) => AmountPrivacyScope(child: child!),
            home: Scaffold(body: entry.value()),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await pumpLoaded(tester);
        expect(find.textContaining(formatted), findsWidgets);
        await AmountPrivacy.setHidden(true);
        await tester.pump();
        expect(find.textContaining(formatted), findsNothing);
        expect(find.textContaining(AmountPrivacy.mask), findsWidgets);
        await AmountPrivacy.setHidden(false);
        await tester.pump();
        expect(find.textContaining(formatted), findsWidgets);
      },
    );
  }

  testWidgets(
    'transfer inputs and wallet balances follow the same privacy preference',
    (tester) async {
      await AmountPrivacy.setHidden(true);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('vi'),
          supportedLocales: const [Locale('vi'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (_, child) => AmountPrivacyScope(child: child!),
          home: Scaffold(
            body: WalletTransferModal(
              wallets: [
                WalletModel.fromJson({
                  'id': 'w1',
                  'name': 'Cash',
                  'balance': amount,
                }),
              ],
              onTransferSuccess: () {},
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await pumpLoaded(tester);
      expect(find.textContaining(formatted), findsNothing);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is EditableText && widget.obscureText,
        ),
        findsWidgets,
      );
    },
  );

  testWidgets(
    'the quick-entry keypad does not reveal the entered amount when hidden',
    (tester) async {
      await AmountPrivacy.setHidden(true);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('vi'),
          supportedLocales: const [Locale('vi'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (_, child) => AmountPrivacyScope(child: child!),
          home: Scaffold(body: AddTransactionModal(onTransactionAdded: () {})),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await pumpLoaded(tester);
      expect(find.textContaining(formatted), findsNothing);
      expect(find.text('${AmountPrivacy.mask} VND'), findsOneWidget);
    },
  );
}
