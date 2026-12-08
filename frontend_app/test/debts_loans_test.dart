import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_app/core/network/api_client.dart';
import 'package:frontend_app/core/network/app_failure.dart';
import 'package:frontend_app/core/services/amount_privacy.dart';
import 'package:frontend_app/core/services/app_preferences.dart';
import 'package:frontend_app/core/services/finance_changes.dart';
import 'package:frontend_app/core/services/storage_service.dart';
import 'package:frontend_app/data/models/debt_loan_model.dart';
import 'package:frontend_app/data/services/debt_loan_api_service.dart';
import 'package:frontend_app/presentation/screens/debts_loans_screen.dart';
import 'package:frontend_app/presentation/widgets/debt_loan_dialogs.dart';

Map<String, dynamic> debt({
  String id = 'd1',
  String type = 'BORROWED',
  String status = 'ACTIVE',
}) => {
  'id': id,
  'personName': 'Person $id',
  'type': type,
  'status': status,
  'currency': 'USD',
  'totalAmount': 100,
  'remainingAmount': 60,
  'interestRate': 2.5,
  'dueDate': '2027-01-01T00:00:00Z',
  'payments': <dynamic>[],
};
Widget app(Widget screen, {String locale = 'en'}) => AmountPrivacyScope(
  child: MaterialApp(
    locale: Locale(locale),
    supportedLocales: const [Locale('en'), Locale('vi')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: screen,
  ),
);

Widget dialogHost(Widget dialog) => app(
  Builder(
    builder: (context) => Scaffold(
      body: TextButton(
        onPressed: () =>
            showDialog<bool>(context: context, builder: (_) => dialog),
        child: const Text('Open'),
      ),
    ),
  ),
);

http.Response response(dynamic data, [int status = 200]) => http.Response(
  jsonEncode({'success': status < 400, 'data': data}),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<void> loaded(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ApiClient original;
  setUp(() async {
    original = ApiClient.shared;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await StorageService.clearAuthData();
    await StorageService.saveSession('access', 'refresh');
    DebtLoanApiService.pending.clear();
    AmountPrivacy.hidden.value = false;
    AppPreferences.shared.baseCurrency = 'USD';
  });
  tearDown(() {
    ApiClient.shared.close();
    ApiClient.shared = original;
    AmountPrivacy.hidden.value = false;
    DebtLoanApiService.pending.clear();
  });

  testWidgets(
    'creates an existing balance with localized principal on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic>? created;
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          if (request.method == 'POST') {
            created = jsonDecode(request.body) as Map<String, dynamic>;
            return response(debt(), 201);
          }
          if (request.url.path.endsWith('/wallets')) return response([]);
          return response(created == null ? [] : [debt()]);
        }),
      );
      await tester.pumpWidget(app(const DebtsLoansScreen()));
      await loaded(tester);
      expect(find.text('No debts or loans yet.'), findsOneWidget);
      await tester.tap(find.text('Create debt or loan'));
      await loaded(tester);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(created, isNull);
      await tester.enterText(find.byType(TextFormField).at(0), 'Alex');
      await tester.enterText(find.byType(TextFormField).at(1), '1,234.56');
      await tester.tap(find.text('Save'));
      await loaded(tester);
      expect(created, containsPair('totalAmount', 1234.56));
      expect(created, containsPair('currency', 'USD'));
      expect(created!.containsKey('walletId'), false);
      expect(created!['requestId'], matches(RegExp(r'^[a-f0-9-]{36}$')));
      expect(find.text('Person d1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('combines direction and status filters', (tester) async {
    ApiClient.shared = ApiClient(
      inner: MockClient(
        (_) async => response([
          debt(),
          debt(id: 'd2', type: 'LENT'),
          debt(id: 'd3', type: 'LENT', status: 'FULLY_PAID'),
        ]),
      ),
    );
    await tester.pumpWidget(app(const DebtsLoansScreen()));
    await loaded(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Lent'));
    await tester.pumpAndSettle();
    expect(find.text('Person d1'), findsNothing);
    expect(find.text('Person d2'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Fully paid'));
    await tester.pumpAndSettle();
    expect(find.text('Person d2'), findsNothing);
    expect(find.text('Person d3'), findsOneWidget);
  });

  testWidgets('shows full repayment history and masks balances and progress', (
    tester,
  ) async {
    final data = debt();
    data['payments'] = List.generate(
      8,
      (i) => {
        'amount': 5,
        'paymentDate': '2026-12-08T00:00:00Z',
        'wallet': {'name': 'Cash'},
        'note': 'Part $i',
      },
    );
    ApiClient.shared = ApiClient(
      inner: MockClient((_) async => response(data)),
    );
    await tester.pumpWidget(app(const DebtLoanDetailScreen(debtId: 'd1')));
    await loaded(tester);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Delete'), findsNothing);
    await tester.scrollUntilVisible(find.text('Part 7'), 400);
    expect(find.text('Part 7'), findsOneWidget);
    AmountPrivacy.hidden.value = true;
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.textContaining('40.0%'), findsNothing);
    expect(find.textContaining('••••'), findsWidgets);
  });

  testWidgets(
    'repayment checks remaining balance, funds and retries the same request after reopening',
    (tester) async {
      final payloads = <Map<String, dynamic>>[];
      final revision = FinanceChanges.revision.value;
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          if (request.method == 'POST') {
            payloads.add(jsonDecode(request.body) as Map<String, dynamic>);
            if (payloads.length == 1) throw http.ClientException('offline');
            return response({}, 201);
          }
          return response([
            {
              'id': 'usd',
              'name': 'Dollar cash',
              'balance': 30,
              'currency': 'USD',
            },
            {
              'id': 'vnd',
              'name': 'Dong cash',
              'balance': 500000,
              'currency': 'VND',
            },
          ]);
        }),
      );
      await tester.pumpWidget(
        dialogHost(
          DebtLoanForm(debt: DebtLoan.fromJson(debt()), payment: true),
        ),
      );
      await tester.tap(find.text('Open'));
      await loaded(tester);
      expect(find.textContaining('Dollar cash'), findsOneWidget);
      expect(find.textContaining('Dong cash'), findsNothing);
      await tester.enterText(find.byType(TextFormField).first, '61');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Amount exceeds the remaining balance'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '31');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(payloads, isEmpty);
      await tester.enterText(find.byType(TextFormField).first, '12.50');
      await tester.tap(find.text('Save'));
      await loaded(tester);
      expect(payloads, hasLength(1));
      expect(DebtLoanApiService.pending, contains('pay/d1'));
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await loaded(tester);
      expect(
        tester.widget<TextFormField>(find.byType(TextFormField).first).enabled,
        false,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Retry'));
      await loaded(tester);
      expect(payloads, hasLength(2));
      expect(payloads[1], payloads[0]);
      expect(payloads[0]['amount'], 12.5);
      expect(payloads[0]['walletId'], 'usd');
      expect(DebtLoanApiService.pending, isEmpty);
      expect(FinanceChanges.revision.value, greaterThan(revision));
    },
  );

  testWidgets(
    'receiving a repayment does not require a positive wallet balance',
    (tester) async {
      Map<String, dynamic>? saved;
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          if (request.method == 'POST') {
            saved = jsonDecode(request.body) as Map<String, dynamic>;
            return response({}, 201);
          }
          return response([
            {
              'id': 'usd',
              'name': 'Empty cash',
              'balance': 0,
              'currency': 'USD',
            },
          ]);
        }),
      );
      await tester.pumpWidget(
        dialogHost(
          DebtLoanForm(
            debt: DebtLoan.fromJson(debt(type: 'LENT')),
            payment: true,
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await loaded(tester);
      expect(find.text('Receive repayment'), findsOneWidget);
      await tester.tap(find.text('Fill remaining amount'));
      await tester.tap(find.text('Save'));
      await loaded(tester);
      expect(saved, containsPair('amount', 60));
    },
  );

  testWidgets('editing clears due date without changing financial fields', (
    tester,
  ) async {
    Map<String, dynamic>? saved;
    ApiClient.shared = ApiClient(
      inner: MockClient((request) async {
        expect(request.method, 'PUT');
        saved = jsonDecode(request.body) as Map<String, dynamic>;
        return response(debt());
      }),
    );
    await tester.pumpWidget(
      dialogHost(DebtLoanForm(debt: DebtLoan.fromJson(debt()))),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    await tester.tap(find.byTooltip('Clear date'));
    await tester.tap(find.text('Save'));
    await loaded(tester);
    expect(saved, containsPair('dueDate', null));
    expect(
      saved!.keys,
      unorderedEquals(['personName', 'dueDate', 'interestRate']),
    );
  });

  testWidgets('error state retries and fully paid records retain history', (
    tester,
  ) async {
    var calls = 0;
    final data = debt(status: 'FULLY_PAID')..['remainingAmount'] = 0;
    ApiClient.shared = ApiClient(
      inner: MockClient((_) async {
        if (++calls == 1) throw http.ClientException('offline');
        return response(data);
      }),
    );
    await tester.pumpWidget(app(const DebtLoanDetailScreen(debtId: 'd1')));
    await loaded(tester);
    await tester.tap(find.text('Retry'));
    await loaded(tester);
    expect(find.text('Repay debt'), findsNothing);
    expect(find.text('No repayments yet.'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Delete'), findsNothing);
  });

  testWidgets(
    'uncertain creation restores its initial wallet and frozen payload',
    (tester) async {
      final payloads = <Map<String, dynamic>>[];
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          if (request.method == 'POST') {
            payloads.add(jsonDecode(request.body) as Map<String, dynamic>);
            if (payloads.length == 1) throw http.ClientException('offline');
            return response(debt(), 201);
          }
          return response([
            {
              'id': 'usd',
              'name': 'Dollar cash',
              'balance': 300,
              'currency': 'USD',
            },
          ]);
        }),
      );
      await tester.pumpWidget(dialogHost(const DebtLoanForm()));
      await tester.tap(find.text('Open'));
      await loaded(tester);
      await tester.enterText(find.byType(TextFormField).at(0), 'Alex');
      await tester.enterText(find.byType(TextFormField).at(1), '125.50');
      final wallets = find.byType(DropdownButtonFormField<String>).at(2);
      await tester.ensureVisible(wallets);
      await tester.tap(wallets);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Dollar cash').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await loaded(tester);
      expect(payloads, hasLength(1));
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await loaded(tester);
      expect(
        tester.widget<TextFormField>(find.byType(TextFormField).first).enabled,
        false,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Retry'));
      await loaded(tester);
      expect(payloads, hasLength(2));
      expect(payloads[1], payloads[0]);
      expect(payloads[0]['walletId'], 'usd');
      expect(payloads[0]['totalAmount'], 125.5);
      expect(DebtLoanApiService.pending, isEmpty);
    },
  );

  test('responses from an earlier account cannot clear the current pending request', () async {
    final received = Completer<void>(), release = Completer<void>();
    ApiClient.shared = ApiClient(
      inner: MockClient((request) async {
        received.complete();
        await release.future;
        return response({});
      }),
    );
    final result = DebtLoanApiService.request(
      '',
      method: 'POST',
      body: {},
      pendingKey: 'create',
    );
    final expectation = expectLater(result, throwsA(isA<AppFailure>()));
    await received.future;
    await StorageService.clearAuthData();
    await StorageService.saveSession('new-access', 'new-refresh');
    DebtLoanApiService.pending['create'] = {'requestId': 'current'};
    release.complete();
    await expectation;
    expect(DebtLoanApiService.pending['create']!['requestId'], 'current');
  });

  test('pending requests clear when the account changes', () async {
    DebtLoanApiService.pending['create'] = {'requestId': 'old'};
    await StorageService.clearAuthData();
    expect(DebtLoanApiService.pending, isEmpty);
  });
}
