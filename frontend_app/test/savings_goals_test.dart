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
import 'package:frontend_app/core/services/finance_changes.dart';
import 'package:frontend_app/core/services/storage_service.dart';
import 'package:frontend_app/data/models/savings_goal_model.dart';
import 'package:frontend_app/data/services/savings_goal_api_service.dart';
import 'package:frontend_app/presentation/screens/savings_goals_screen.dart';
import 'package:frontend_app/presentation/widgets/savings_goal_dialogs.dart';

Map<String, dynamic> goal({String id = 'g1', String status = 'IN_PROGRESS'}) =>
    {
      'id': id,
      'name': 'Travel $id',
      'currency': 'USD',
      'status': status,
      'targetAmount': 100,
      'currentAmount': 20,
      'openingAmount': 10,
      'targetDate': '2027-05-01T00:00:00Z',
      'contributions': <dynamic>[],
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
    SavingsGoalApiService.pendingDeposits.clear();
    AmountPrivacy.hidden.value = false;
    AppPreferences.shared.baseCurrency = 'USD';
  });
  tearDown(() {
    ApiClient.shared.close();
    ApiClient.shared = original;
    AmountPrivacy.hidden.value = false;
    SavingsGoalApiService.pendingDeposits.clear();
  });

  testWidgets(
    'empty state creates a goal with localized amount and validates first',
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
            return response(goal(), 201);
          }
          return response(created == null ? [] : [goal()]);
        }),
      );
      await tester.pumpWidget(app(const SavingsGoalsScreen()));
      await loaded(tester);
      expect(
        find.text('No savings goals yet. Create one to get started.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Create goal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(created, isNull);
      await tester.enterText(find.byType(TextFormField).at(0), 'Travel');
      await tester.enterText(find.byType(TextFormField).at(1), '1,234.56');
      await tester.tap(find.text('Save'));
      await loaded(tester);
      expect(created, containsPair('targetAmount', 1234.56));
      expect(created, containsPair('currentAmount', 0));
      expect(created, containsPair('currency', 'USD'));
      expect(find.text('Travel g1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('filters goals by status', (tester) async {
    ApiClient.shared = ApiClient(
      inner: MockClient(
        (_) async => response([
          goal(),
          goal(id: 'g2', status: 'ACHIEVED'),
          goal(id: 'g3', status: 'CANCELLED'),
        ]),
      ),
    );
    await tester.pumpWidget(app(const SavingsGoalsScreen()));
    await loaded(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Achieved'));
    await tester.pumpAndSettle();
    expect(find.text('Travel g2'), findsOneWidget);
    expect(find.text('Travel g1'), findsNothing);
    expect(find.text('Travel g3'), findsNothing);
  });

  testWidgets('detail displays all history and masks amounts and progress', (
    tester,
  ) async {
    final data = goal();
    data['contributions'] = List.generate(
      8,
      (i) => {
        'id': 'c$i',
        'amount': 1.25,
        'contributionDate': '2026-12-08T00:00:00Z',
        'wallet': {'name': 'Cash'},
        'note': 'Contribution $i',
      },
    );
    ApiClient.shared = ApiClient(
      inner: MockClient((_) async => response(data)),
    );
    await tester.pumpWidget(app(const SavingsGoalDetailScreen(goalId: 'g1')));
    await loaded(tester);
    expect(find.text('Opening savings'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Contribution 7'), 400);
    expect(find.text('Contribution 7'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 2500));
    await tester.pumpAndSettle();
    await AmountPrivacy.setHidden(true);
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.textContaining('20.0%'), findsNothing);
    expect(find.textContaining(AmountPrivacy.mask), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'deposit validates funds and retries an uncertain request with the same payload',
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
        dialogHost(SavingsDepositForm(goal: SavingsGoal.fromJson(goal()))),
      );
      await tester.tap(find.text('Open'));
      await loaded(tester);
      expect(find.textContaining('Dollar cash'), findsOneWidget);
      expect(find.textContaining('Dong cash'), findsNothing);
      await tester.enterText(find.byType(TextFormField).first, '31');
      await tester.tap(find.widgetWithText(FilledButton, 'Contribute'));
      await tester.pumpAndSettle();
      expect(payloads, isEmpty);
      await tester.enterText(find.byType(TextFormField).first, '12.50');
      await tester.tap(find.widgetWithText(FilledButton, 'Contribute'));
      await loaded(tester);
      expect(payloads, hasLength(1));
      expect(
        find.textContaining('This request is unconfirmed.'),
        findsOneWidget,
      );
      // Closing and reopening preserves the uncertain request in the current session.
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await loaded(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Retry'));
      await loaded(tester);
      expect(payloads, hasLength(2));
      expect(payloads[1], payloads[0]);
      expect(payloads[0]['amount'], 12.5);
      expect(payloads[0]['walletId'], 'usd');
      expect(SavingsGoalApiService.pendingDeposits, isEmpty);
      expect(FinanceChanges.revision.value, greaterThan(revision));
    },
  );

  testWidgets('edit can clear target date and keeps goal currency fixed', (
    tester,
  ) async {
    Map<String, dynamic>? saved;
    ApiClient.shared = ApiClient(
      inner: MockClient((request) async {
        saved = jsonDecode(request.body) as Map<String, dynamic>;
        expect(request.method, 'PUT');
        return response(goal());
      }),
    );
    await tester.pumpWidget(
      dialogHost(SavingsGoalForm(goal: SavingsGoal.fromJson(goal()))),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    await tester.tap(find.byTooltip('Clear target date'));
    await tester.tap(find.text('Save'));
    await loaded(tester);
    expect(saved, containsPair('targetDate', null));
    expect(saved!.containsKey('currentAmount'), false);
    expect(saved!.containsKey('currency'), false);
  });

  testWidgets(
    'error state retries and cancelled goals keep history without accepting new deposits',
    (tester) async {
      var calls = 0;
      ApiClient.shared = ApiClient(
        inner: MockClient((_) async {
          if (++calls == 1) throw http.ClientException('offline');
          return response(goal(status: 'CANCELLED'));
        }),
      );
      await tester.pumpWidget(app(const SavingsGoalDetailScreen(goalId: 'g1')));
      await loaded(tester);
      await tester.tap(find.text('Retry'));
      await loaded(tester);
      expect(find.text('Contribution history'), findsOneWidget);
      expect(find.text('Resume goal'), findsOneWidget);
      expect(find.text('Contribute'), findsNothing);
      expect(find.text('Delete goal'), findsNothing);
    },
  );

  test(
    'pending contributions are cleared when the signed in account changes',
    () async {
      SavingsGoalApiService.pendingDeposits['g1'] = {'requestId': 'old'};
      await StorageService.clearAuthData();
      expect(SavingsGoalApiService.pendingDeposits, isEmpty);
    },
  );
}
