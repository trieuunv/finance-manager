import 'dart:async';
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
import 'package:frontend_app/data/models/transaction_filters.dart';
import 'package:frontend_app/presentation/tabs/transactions_tab.dart';

Widget app({double scale = 1}) => MaterialApp(
  theme: appTheme(Brightness.light),
  locale: const Locale('en'),
  supportedLocales: const [Locale('vi'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: AmountPrivacyScope(child: child!),
  ),
  home: const Scaffold(body: TransactionsTab()),
);

http.Response json(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<void> loaded(WidgetTester tester) async {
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
    'saved criteria and advanced form fit a narrow screen with large text and hidden amounts',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() => AmountPrivacy.hidden.value = false);
      ApiClient.shared = ApiClient(
        inner: MockClient(
          (request) async => json({
            'data': request.url.path.endsWith('/saved-searches')
                ? [
                    {
                      'id': 's1',
                      'name': 'Trip',
                      'filters': {
                        'walletId': 'deleted-wallet',
                        'categoryId': 'deleted-category',
                        'startDate': '2026-12-01',
                        'endDate': '2026-12-04',
                        'minAmount': 1234.5,
                        'maxAmount': 2000.0,
                      },
                    },
                  ]
                : [],
          }),
        ),
      );
      addTearDown(ApiClient.shared.close);
      await tester.pumpWidget(app(scale: 2));
      await loaded(tester);
      await tester.ensureVisible(find.byTooltip('Saved searches'));
      await tester.tap(find.byTooltip('Saved searches'));
      await loaded(tester);
      await tester.tap(find.text('Trip'));
      await loaded(tester);
      expect(find.text('No longer available'), findsNWidgets(2));
      AmountPrivacy.hidden.value = true;
      await tester.pump();
      expect(find.textContaining('1,234'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Advanced filters (4)'));
      await tester.tap(find.text('Advanced filters (4)'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester
            .widgetList<TextField>(find.byType(TextField))
            .where((field) => field.obscureText)
            .length,
        2,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    },
  );

  test(
    'saved calendar dates round trip and requests span the full local day',
    () {
      const filters = TransactionFilters(
        search: 'coffee',
        startDate: '2026-12-04',
        endDate: '2026-12-04',
        minAmount: 0,
        maxAmount: 20,
        currency: 'USD',
        sortBy: 'amount',
        sortOrder: 'asc',
      );
      final restored = TransactionFilters.fromJson(
        jsonDecode(jsonEncode(filters.toJson())),
      );
      expect(restored.toJson(), filters.toJson());
      final query = restored.toQuery();
      expect(
        DateTime.parse(query['startDate']!).toLocal(),
        DateTime(2026, 12, 4),
      );
      expect(
        DateTime.parse(query['endDate']!).toLocal(),
        DateTime(2026, 12, 5).subtract(const Duration(milliseconds: 1)),
      );
      expect(query['minAmount'], '0.0');
      expect(restored.change({'minAmount': null}).minAmount, null);
      expect(restored.change({'search': ''}).search, '');
    },
  );

  testWidgets(
    'combined filters, sorting and saved search CRUD restore the full query',
    (tester) async {
      final queries = <Map<String, String>>[];
      final saved = <Map<String, dynamic>>[];
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          final path = request.url.path;
          if (path.contains('/saved-searches')) {
            if (request.method == 'POST') {
              saved.add({
                'id': 's1',
                ...jsonDecode(request.body) as Map<String, dynamic>,
              });
            } else if (request.method == 'PATCH') {
              saved[0] = {
                'id': 's1',
                ...jsonDecode(request.body) as Map<String, dynamic>,
              };
            } else if (request.method == 'DELETE') {
              saved.clear();
            }
            return json({'data': saved});
          }
          if (path.endsWith('/wallets')) {
            return json({
              'data': [
                {'id': 'w1', 'name': 'Cash', 'currency': 'USD'},
              ],
              'netWorth': 0,
            });
          }
          if (path.endsWith('/categories')) {
            return json({
              'data': [
                {
                  'id': 'food',
                  'name': 'Food',
                  'subCategories': [
                    {
                      'id': 'coffee-category',
                      'parentId': 'food',
                      'name': 'Coffee',
                    },
                  ],
                },
              ],
            });
          }
          if (path.endsWith('/transactions')) {
            queries.add(request.url.queryParameters);
          }
          return json({'data': []});
        }),
      );
      addTearDown(ApiClient.shared.close);
      await tester.pumpWidget(app());
      await loaded(tester);
      await tester.enterText(find.byType(TextField).first, 'coffee');
      await tester.pump(const Duration(milliseconds: 350));
      await loaded(tester);
      await tester.tap(find.text('Advanced filters'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Minimum amount'),
        '20',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Maximum amount'),
        '10',
      );
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(
        find.text('Minimum amount must not exceed maximum amount'),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Maximum amount'),
        '100',
      );
      await tester.tap(find.text('All currencies'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('USD').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await loaded(tester);
      expect(queries.last, containsPair('minAmount', '20.0'));
      expect(queries.last, containsPair('maxAmount', '100.0'));
      expect(queries.last, containsPair('currency', 'USD'));
      await tester.tap(find.text('Newest first'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Amount: low to high').last);
      await loaded(tester);
      expect(queries.last, containsPair('sortBy', 'amount'));
      expect(queries.last, containsPair('sortOrder', 'asc'));

      await tester.tap(find.text('All categories'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food · Coffee').last);
      await loaded(tester);
      expect(queries.last, containsPair('categoryId', 'coffee-category'));

      await tester.tap(find.byTooltip('Save search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Coffee');
      await tester.tap(find.text('Save'));
      await loaded(tester);
      expect(saved.single['name'], 'Coffee');
      final expected = Map<String, String>.from(queries.last);
      await tester.ensureVisible(find.text('Reset'));
      await tester.tap(find.text('Reset'));
      await tester.pump(const Duration(milliseconds: 350));
      await loaded(tester);
      expect(queries.last.containsKey('search'), false);
      await tester.ensureVisible(find.byTooltip('Saved searches'));
      await tester.tap(find.byTooltip('Saved searches'));
      await loaded(tester);
      await tester.tap(find.text('Coffee'));
      await tester.pump(const Duration(milliseconds: 350));
      await loaded(tester);
      expect(queries.last, expected);
      expect(find.text('coffee'), findsOneWidget);

      await tester.ensureVisible(find.byTooltip('Saved searches'));
      await tester.tap(find.byTooltip('Saved searches'));
      await loaded(tester);
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Morning coffee');
      await tester.tap(find.text('Save'));
      await loaded(tester);
      expect(find.text('Morning coffee'), findsOneWidget);
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await loaded(tester);
      expect(saved, isEmpty);
      expect(
        find.text(
          'No saved searches yet. Save your current filters to reuse them.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'debounces typing, ignores stale responses and leaves controls usable after errors',
    (tester) async {
      final pending = Completer<http.Response>();
      final reads = <String>[];
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          if (request.url.path.endsWith('/transactions')) {
            final search = request.url.queryParameters['search'] ?? '';
            reads.add(search);
            if (search == 'old') return pending.future;
            if (search == 'error') {
              return json({'message': 'Temporary error'}, 500);
            }
          }
          return json({'data': []});
        }),
      );
      addTearDown(ApiClient.shared.close);
      await tester.pumpWidget(app());
      await loaded(tester);
      await tester.enterText(find.byType(TextField), 'o');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(find.byType(TextField), 'old');
      await tester.pump(const Duration(milliseconds: 350));
      // Let storage and metadata complete without waiting for the pending transaction.
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      expect(reads, ['', 'old']);
      await tester.enterText(find.byType(TextField), 'new');
      await tester.pump(const Duration(milliseconds: 350));
      await loaded(tester);
      pending.complete(
        json({
          'data': [
            {'id': 'stale', 'note': 'Stale response', 'amount': 1},
          ],
        }),
      );
      await loaded(tester);
      expect(find.textContaining('Stale response'), findsNothing);
      await tester.enterText(find.byType(TextField), 'error');
      await tester.pump(const Duration(milliseconds: 350));
      await loaded(tester);
      expect(find.byType(TextField), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'recovered');
      await tester.pump(const Duration(milliseconds: 350));
      await loaded(tester);
      expect(reads.last, 'recovered');
      expect(find.text('No transactions found'), findsOneWidget);
    },
  );
}
