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
import 'package:frontend_app/data/models/recurring_schedule_model.dart';
import 'package:frontend_app/data/services/recurring_api_service.dart';
import 'package:frontend_app/presentation/screens/recurring_transactions_screen.dart';
import 'package:frontend_app/presentation/widgets/recurring_schedule_form.dart';

Map<String, dynamic> schedule({
  String id = 'r1',
  bool active = true,
  String next = '2026-01-01T00:00:00Z',
}) => {
  'id': id,
  'name': 'Rent $id',
  'walletId': 'usd',
  'categoryId': 'expense',
  'currency': 'USD',
  'timeZone': 'UTC',
  'type': 'EXPENSE',
  'frequency': 'MONTHLY',
  'amount': 12.5,
  'startDate': '2026-01-01T09:00:47Z',
  'endDate': null,
  'nextExecutionDate': next,
  'isActive': active,
  'version': 1,
  'executionCount': 1,
  'wallet': {'name': 'Cash'},
  'category': {'name': 'Rent'},
  'note': '',
};
Map<String, dynamic> execution(String id, {String status = 'SUCCEEDED'}) => {
  'id': id,
  'scheduledFor': '2026-01-01T00:00:00Z',
  'attemptedAt': '2026-01-02T00:00:00Z',
  'status': status,
  'source': 'AUTOMATIC',
  'amount': 12.5,
  'currency': 'USD',
  'type': 'EXPENSE',
  'walletName': 'Cash',
  'categoryName': 'Rent',
  'note': 'Attempt $id',
  'transactionId': 'transaction',
  if (status == 'FAILED') 'errorCode': 'INSUFFICIENT_BALANCE',
};
http.Response history(List<dynamic> rows, {String? cursor}) => http.Response(
  jsonEncode({'success': true, 'data': rows, 'nextCursor': cursor}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
http.Response resources(http.Request request) => response(
  request.url.path.endsWith('/wallets')
      ? [
          {'id': 'usd', 'name': 'Cash', 'currency': 'USD', 'balance': 0},
        ]
      : [
          {
            'id': 'expense',
            'name': 'Rent',
            'type': 'EXPENSE',
            'subCategories': [],
          },
          {
            'id': 'income',
            'name': 'Salary',
            'type': 'INCOME',
            'subCategories': [],
          },
        ],
);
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
    RecurringApiService.pending.clear();
    AmountPrivacy.hidden.value = false;
    AppPreferences.shared.baseCurrency = 'USD';
  });
  tearDown(() {
    ApiClient.shared.close();
    ApiClient.shared = original;
    AmountPrivacy.hidden.value = false;
    RecurringApiService.pending.clear();
  });

  testWidgets(
    'creates a localized schedule on a narrow screen with wall-clock time',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic>? saved;
      ApiClient.shared = ApiClient(
        inner: MockClient((r) async {
          if (r.method == 'POST') {
            saved = jsonDecode(r.body) as Map<String, dynamic>;
            return response(schedule(), 201);
          }
          if (r.url.path.endsWith('/wallets') ||
              r.url.path.endsWith('/categories')) {
            return resources(r);
          }
          return response(saved == null ? [] : [schedule()]);
        }),
      );
      await tester.pumpWidget(app(const RecurringTransactionsScreen()));
      await loaded(tester);
      await tester.tap(find.text('Create schedule'));
      await loaded(tester);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved, isNull);
      await tester.enterText(find.byType(TextFormField).at(0), 'Rent');
      final amount = find.byType(TextFormField).at(1);
      await tester.ensureVisible(amount);
      await tester.enterText(amount, '1,234.56');
      await tester.tap(find.text('Save'));
      await loaded(tester);
      expect(saved, containsPair('amount', 1234.56));
      expect(saved, containsPair('walletId', 'usd'));
      expect(saved, containsPair('timeZone', 'Asia/Ho_Chi_Minh'));
      expect(DateTime.parse(saved!['startDate'] as String).hour, 2);
      expect(saved!['requestId'], isNotEmpty);
      expect(find.text('Rent r1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('filters active paused and finished schedules', (tester) async {
    final finished = schedule(
      id: 'r3',
      active: false,
      next: '2026-02-01T00:00:00Z',
    )..['endDate'] = '2026-01-01T00:00:00Z';
    ApiClient.shared = ApiClient(
      inner: MockClient(
        (_) async =>
            response([schedule(), schedule(id: 'r2', active: false), finished]),
      ),
    );
    await tester.pumpWidget(app(const RecurringTransactionsScreen()));
    await loaded(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Paused'));
    await tester.pumpAndSettle();
    expect(find.text('Rent r2'), findsOneWidget);
    expect(find.text('Rent r1'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Finished'));
    await tester.pumpAndSettle();
    expect(find.text('Rent r3'), findsOneWidget);
  });

  testWidgets('paginates history with retry and masks amounts', (tester) async {
    var moreCalls = 0;
    ApiClient.shared = ApiClient(
      inner: MockClient((r) async {
        if (r.url.path.endsWith('/executions')) {
          if (r.url.queryParameters.containsKey('cursor')) {
            if (++moreCalls == 1) throw http.ClientException('offline');
            return history([execution('old')]);
          }
          return history([execution('new', status: 'FAILED')], cursor: 'new');
        }
        return response(schedule());
      }),
    );
    await tester.pumpWidget(app(const RecurringDetailScreen(scheduleId: 'r1')));
    await loaded(tester);
    await tester.scrollUntilVisible(find.text('Load older executions'), 300);
    await tester.tap(find.text('Load older executions'));
    await loaded(tester);
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await loaded(tester);
    await tester.scrollUntilVisible(find.text('Attempt old'), 300);
    expect(find.text('Attempt old'), findsOneWidget);
    AmountPrivacy.hidden.value = true;
    await tester.pumpAndSettle();
    expect(find.textContaining('••••'), findsWidgets);
    expect(moreCalls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'retries an uncertain execution after reopening a finished schedule',
    (tester) async {
      final payloads = <Map<String, dynamic>>[];
      final revision = FinanceChanges.revision.value;
      final row = schedule();
      ApiClient.shared = ApiClient(
        inner: MockClient((r) async {
          if (r.method == 'POST') {
            payloads.add(jsonDecode(r.body) as Map<String, dynamic>);
            row['isActive'] = false;
            row['endDate'] = '2026-01-01T00:00:00Z';
            row['nextExecutionDate'] = '2026-02-01T00:00:00Z';
            row['version'] = 2;
            if (payloads.length == 1) throw http.ClientException('offline');
            return response({'execution': execution('done')}, 201);
          }
          if (r.url.path.endsWith('/executions')) {
            return history(payloads.isEmpty ? [] : [execution('done')]);
          }
          return response(row);
        }),
      );
      await tester.pumpWidget(
        app(const RecurringDetailScreen(scheduleId: 'r1')),
      );
      await loaded(tester);
      await tester.tap(find.text('Run due occurrence'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Run'));
      await loaded(tester);
      expect(payloads, hasLength(1));
      expect(RecurringApiService.pending, contains('run/r1'));
      await tester.pumpWidget(app(const Scaffold()));
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        app(const RecurringDetailScreen(scheduleId: 'r1')),
      );
      await loaded(tester);
      await tester.tap(find.text('Retry execution'));
      await loaded(tester);
      expect(payloads, hasLength(2));
      expect(payloads[1], payloads[0]);
      expect(payloads[0]['version'], 1);
      expect(RecurringApiService.pending, isEmpty);
      expect(FinanceChanges.revision.value, greaterThan(revision));
    },
  );

  testWidgets('confirmed failures allow retry with a fresh request ID', (
    tester,
  ) async {
    final payloads = <Map<String, dynamic>>[];
    ApiClient.shared = ApiClient(
      inner: MockClient((r) async {
        if (r.method == 'POST') {
          payloads.add(jsonDecode(r.body) as Map<String, dynamic>);
          return response({
            'execution': execution(
              'attempt${payloads.length}',
              status: payloads.length == 1 ? 'FAILED' : 'SUCCEEDED',
            ),
          }, 201);
        }
        if (r.url.path.endsWith('/executions')) {
          return history([
            if (payloads.isNotEmpty) execution('failed', status: 'FAILED'),
          ]);
        }
        return response(schedule());
      }),
    );
    await tester.pumpWidget(app(const RecurringDetailScreen(scheduleId: 'r1')));
    await loaded(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Run due occurrence'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Run'));
      await loaded(tester);
      expect(RecurringApiService.pending, isEmpty);
    }
    expect(payloads[0]['requestId'], isNot(payloads[1]['requestId']));
  });

  testWidgets('edits retain the exact start and clear the end date', (
    tester,
  ) async {
    final row = schedule()..['endDate'] = '2027-05-01T00:00:00Z';
    Map<String, dynamic>? saved;
    ApiClient.shared = ApiClient(
      inner: MockClient((r) async {
        if (r.method == 'PUT') {
          saved = jsonDecode(r.body) as Map<String, dynamic>;
          return response(row);
        }
        return resources(r);
      }),
    );
    await tester.pumpWidget(
      dialogHost(
        RecurringScheduleForm(schedule: RecurringSchedule.fromJson(row)),
      ),
    );
    await tester.tap(find.text('Open'));
    await loaded(tester);
    await tester.ensureVisible(find.byTooltip('Clear end date'));
    await tester.tap(find.byTooltip('Clear end date'));
    await tester.tap(find.text('Save'));
    await loaded(tester);
    expect(saved, containsPair('endDate', null));
    expect(DateTime.parse(saved!['startDate'] as String).second, 47);
    expect(saved, containsPair('version', 1));
  });

  testWidgets('future schedules cannot run early and pause retains history', (
    tester,
  ) async {
    final row = schedule(next: '2050-01-01T00:00:00Z');
    Map<String, dynamic>? saved;
    ApiClient.shared = ApiClient(
      inner: MockClient((r) async {
        if (r.method == 'PUT') {
          saved = jsonDecode(r.body) as Map<String, dynamic>;
          row['isActive'] = false;
          row['version'] = 2;
          return response(row);
        }
        if (r.url.path.endsWith('/executions')) {
          return history([execution('h1')]);
        }
        return response(row);
      }),
    );
    await tester.pumpWidget(app(const RecurringDetailScreen(scheduleId: 'r1')));
    await loaded(tester);
    expect(find.text('Run due occurrence'), findsNothing);
    expect(find.widgetWithText(TextButton, 'Delete'), findsNothing);
    await tester.tap(find.text('Pause schedule'));
    await loaded(tester);
    expect(saved, containsPair('isActive', false));
    expect(saved, containsPair('version', 1));
    expect(find.text('Resume schedule'), findsOneWidget);
  });

  testWidgets('unconfirmed creation restores its frozen payload', (
    tester,
  ) async {
    final payloads = <Map<String, dynamic>>[];
    ApiClient.shared = ApiClient(
      inner: MockClient((r) async {
        if (r.method == 'POST') {
          payloads.add(jsonDecode(r.body) as Map<String, dynamic>);
          if (payloads.length == 1) throw http.ClientException('offline');
          return response(schedule(), 201);
        }
        return resources(r);
      }),
    );
    await tester.pumpWidget(dialogHost(const RecurringScheduleForm()));
    await tester.tap(find.text('Open'));
    await loaded(tester);
    await tester.enterText(find.byType(TextFormField).at(0), 'Rent');
    final amount = find.byType(TextFormField).at(1);
    await tester.ensureVisible(amount);
    await tester.enterText(amount, '12.50');
    await tester.tap(find.text('Save'));
    await loaded(tester);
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
    expect(RecurringApiService.pending, isEmpty);
  });

  testWidgets(
    'stale occurrence rejection refreshes without retaining an unusable retry',
    (tester) async {
      final row = schedule();
      ApiClient.shared = ApiClient(
        inner: MockClient((r) async {
          if (r.method == 'POST') {
            row['version'] = 2;
            row['nextExecutionDate'] = '2050-01-01T00:00:00Z';
            return http.Response(
              jsonEncode({
                'message': 'Lịch vừa thay đổi; hãy làm mới trước khi thực thi',
              }),
              409,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (r.url.path.endsWith('/executions')) return history([]);
          return response(row);
        }),
      );
      await tester.pumpWidget(
        app(const RecurringDetailScreen(scheduleId: 'r1')),
      );
      await loaded(tester);
      await tester.tap(find.text('Run due occurrence'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Run'));
      await loaded(tester);
      expect(RecurringApiService.pending, isEmpty);
      expect(find.text('Retry execution'), findsNothing);
      expect(find.text('Run due occurrence'), findsNothing);
    },
  );

  test('pending executions are scoped to the signed-in session', () async {
    RecurringApiService.pending['run/r1'] = {'requestId': 'old'};
    await StorageService.clearAuthData();
    expect(RecurringApiService.pending, isEmpty);
  });
}
