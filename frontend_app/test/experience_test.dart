import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_app/core/localization/app_strings.dart';
import 'package:frontend_app/core/network/api_client.dart';
import 'package:frontend_app/core/network/app_failure.dart';
import 'package:frontend_app/core/services/amount_privacy.dart';
import 'package:frontend_app/core/services/app_preferences.dart';
import 'package:frontend_app/core/services/storage_service.dart';
import 'package:frontend_app/core/theme/app_theme.dart';
import 'package:frontend_app/data/models/user_model.dart';
import 'package:frontend_app/presentation/screens/home_screen.dart';
import 'package:frontend_app/presentation/screens/onboarding_screen.dart';
import 'package:frontend_app/presentation/tabs/wallets_tab.dart';
import 'package:frontend_app/presentation/tabs/dashboard_tab.dart';
import 'package:frontend_app/presentation/tabs/transactions_tab.dart';
import 'package:frontend_app/presentation/tabs/budgets_tab.dart';
import 'package:frontend_app/presentation/tabs/reports_tab.dart';
import 'package:frontend_app/presentation/widgets/appearance_settings.dart';
import 'package:frontend_app/presentation/widgets/load_error.dart';
import 'package:frontend_app/presentation/widgets/add_transaction_modal.dart';

final user = UserModel(
  id: 'u1',
  email: 'fixture@example.invalid',
  fullName: 'Fixture',
  baseCurrency: 'USD',
);

Widget app(Widget child, {double scale = 1}) => ListenableBuilder(
  listenable: AppPreferences.shared,
  builder: (_, _) => MaterialApp(
    theme: appTheme(Brightness.light),
    darkTheme: appTheme(Brightness.dark),
    themeMode: AppPreferences.shared.themeMode,
    locale: AppPreferences.shared.locale,
    supportedLocales: const [Locale('vi'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: child,
  ),
);

http.Response json(Object data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
http.Response fixture(http.Request request) {
  final path = request.url.path;
  if (path.endsWith('/wallets')) {
    return json({
      'data': [
        {
          'id': 'w1',
          'name': 'Cash fixture',
          'type': 'CASH',
          'balance': 1250.50,
          'currency': 'USD',
        },
      ],
      'netWorth': 1250.50,
      'baseCurrency': 'USD',
    });
  }
  if (path.endsWith('/summary')) {
    return json({
      'data': {
        'totalIncome': 100,
        'totalExpense': 20,
        'netSavings': 80,
        'categoryBreakdown': [
          {
            'categoryName': 'Food fixture',
            'totalAmount': 20,
            'percentage': 100,
          },
        ],
      },
    });
  }
  if (path.endsWith('/transactions')) {
    return json({
      'data': [
        {
          'id': 't1',
          'walletId': 'w1',
          'amount': 20,
          'type': 'EXPENSE',
          'transactionDate': '2026-12-03T10:00:00Z',
          'wallet': {'id': 'w1', 'name': 'Cash fixture', 'currency': 'USD'},
          'category': {'id': 'c1', 'name': 'Food fixture'},
        },
      ],
    });
  }
  if (path.endsWith('/budgets')) {
    return json({
      'data': [
        {
          'id': 'b1',
          'amount': 100,
          'spent': 20,
          'remaining': 80,
          'percentage': 20,
          'status': 'NORMAL',
        },
      ],
    });
  }
  return json({'data': []});
}

Future<void> loaded(WidgetTester tester) async {
  for (var i = 0; i < 25; i++) {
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
    await AppPreferences.shared.setLanguage('en');
    AppPreferences.shared.setCurrency('USD');
    AmountPrivacy.hidden.value = false;
    ApiClient.onSessionExpired = null;
    ApiClient.shared = ApiClient(
      inner: MockClient((request) async => fixture(request)),
    );
  });
  tearDown(() {
    ApiClient.shared.close();
    ApiClient.onSessionExpired = null;
  });

  test('appearance survives restart without touching credentials or cached financial data', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('wallet.fixture', 'unchanged');
    await AppPreferences.shared.setTheme(ThemeMode.light);
    final restored = AppPreferences();
    await restored.load();
    expect(restored.themeMode, ThemeMode.light);
    expect(restored.locale.languageCode, 'en');
    expect(prefs.getString('wallet.fixture'), 'unchanged');
    expect(await StorageService.getToken(), 'fixture-access');
  });

  test('network, server and timeout failures preserve sessions and never repeat a mutation', () async {
    var expired = false;
    ApiClient.onSessionExpired = () => expired = true;
    for (final kind in [
      FailureKind.network,
      FailureKind.server,
      FailureKind.timeout,
    ]) {
      var calls = 0;
      final client = ApiClient(
        requestTimeout: const Duration(milliseconds: 10),
        inner: MockClient((_) async {
          calls++;
          if (kind == FailureKind.network) {
            throw http.ClientException('offline');
          }
          if (kind == FailureKind.timeout) {
            await Future<void>.delayed(const Duration(milliseconds: 30));
          }
          return http.Response('gateway unavailable', 503);
        }),
      );
      await expectLater(
        client.post(
          Uri.parse('http://localhost/api/v1/transactions'),
          headers: {'Authorization': 'Bearer fixture-access'},
          body: '{}',
        ),
        throwsA(isA<AppFailure>().having((error) => error.kind, 'kind', kind)),
      );
      expect(calls, 1);
      expect(await StorageService.getRefreshToken(), 'fixture-refresh');
      expect(expired, false);
      client.close();
    }
  });

  testWidgets('theme and language update live without resetting form input', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      app(
        Scaffold(
          body: ListView(
            children: [
              const AppearanceSettings(),
              TextField(controller: controller),
            ],
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'retained input');
    await tester.runAsync(() => AppPreferences.shared.setTheme(ThemeMode.dark));
    await tester.runAsync(() => AppPreferences.shared.setLanguage('vi'));
    await tester.pumpAndSettle();
    expect(find.text('Giao diện & Ngôn ngữ'), findsOneWidget);
    expect(controller.text, 'retained input');
    expect(
      Theme.of(tester.element(find.byType(AppearanceSettings))).brightness,
      Brightness.dark,
    );
    await tester.runAsync(() => AppPreferences.shared.setLanguage('en'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance & Language'), findsOneWidget);
  });

  testWidgets('system theme follows device brightness changes', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(app(const Scaffold(body: AppearanceSettings())));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(AppearanceSettings))).brightness,
      Brightness.dark,
    );
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(AppearanceSettings))).brightness,
      Brightness.light,
    );
  });

  testWidgets('quick entry remains usable on a narrow screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      app(
        Scaffold(body: AddTransactionModal(onTransactionAdded: () {})),
        scale: 2,
      ),
    );
    await loaded(tester);
    expect(find.text('Quick transaction'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final screen in <Widget>[
    DashboardTab(user: user, onOpenAddTransaction: () {}),
    const TransactionsTab(),
    const BudgetsTab(),
    const ReportsTab(),
  ]) {
    testWidgets(
      '${screen.runtimeType} exposes failed reads and recovers on retry',
      (tester) async {
        var offline = true;
        ApiClient.shared = ApiClient(
          inner: MockClient((request) async {
            if (offline) return http.Response('gateway outage', 503);
            return fixture(request);
          }),
        );
        await tester.pumpWidget(app(Scaffold(body: screen)));
        await loaded(tester);
        expect(find.byType(LoadError), findsOneWidget);
        expect(
          find.text(
            'The service is temporarily unavailable. Please try again later.',
          ),
          findsOneWidget,
        );
        offline = false;
        await tester.tap(find.text('Retry'));
        await loaded(tester);
        expect(find.byType(LoadError), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'offline wallets show retry rather than an empty dataset; retry recovers',
    (tester) async {
      var offline = true;
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          if (offline) throw http.ClientException('private transport detail');
          return json({'data': [], 'netWorth': 0});
        }),
      );
      await tester.pumpWidget(app(const Scaffold(body: WalletsTab())));
      await loaded(tester);
      expect(find.byType(LoadError), findsOneWidget);
      expect(
        find.text('No connection. Check your network and retry.'),
        findsOneWidget,
      );
      expect(
        find.text('No wallets yet. Create your first wallet to get started.'),
        findsNothing,
      );
      expect(await tester.runAsync(StorageService.getToken), 'fixture-access');
      offline = false;
      await tester.tap(find.text('Retry'));
      await loaded(tester);
      expect(find.byType(LoadError), findsNothing);
      expect(
        find.text('No wallets yet. Create your first wallet to get started.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'locale formats dates and real wallet currencies; names are never translated',
    (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        app(
          Builder(
            builder: (value) {
              context = value;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(context.money(1234.5, currency: 'USD'), contains('1,234.50'));
      expect(context.date(DateTime(2026, 12, 3)), '12/3/2026');
      expect(context.parseAmount('1,234.50'), 1234.5);
      expect(context.parseAmount('10.50'), 10.5);
      expect(context.parseAmount('1.234,50'), isNull);
      expect(context.tr('Xin chào, {0} 👋', ['{1}']), 'Hello, {1} 👋');
      await tester.runAsync(() => AppPreferences.shared.setLanguage('vi'));
      await tester.pumpAndSettle();
      expect(context.money(1234.5, currency: 'USD'), contains('1.234,50'));
      expect(context.date(DateTime(2026, 12, 3)), '3/12/2026');
      expect(context.parseAmount('1.234,50'), 1234.5);
      expect(context.parseAmount('10,50'), 10.5);
      expect(context.parseAmount('10.50'), isNull);
    },
  );

  for (final width in [320.0, 840.0, 1280.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'home navigation supports width $width and text scale $scale',
        (tester) async {
          tester.view.physicalSize = Size(width, 1100);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(app(HomeScreen(user: user), scale: scale));
          await loaded(tester);
          expect(
            find.byType(NavigationRail),
            width >= 840 ? findsOneWidget : findsNothing,
          );
          for (final icon in [
            Icons.home_outlined,
            Icons.receipt_long_outlined,
            Icons.account_balance_wallet_outlined,
            Icons.pie_chart_outline,
            Icons.bar_chart,
          ]) {
            await tester.ensureVisible(find.byIcon(icon).first);
            await tester.tap(find.byIcon(icon).first);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
        },
      );
    }
  }

  testWidgets(
    'successful mutations refresh every mounted tab and preserve search filters',
    (tester) async {
      final reads = <String, int>{};
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          if (request.method == 'GET') {
            reads.update(
              request.url.path,
              (count) => count + 1,
              ifAbsent: () => 1,
            );
          }
          return fixture(request);
        }),
      );
      await tester.pumpWidget(app(HomeScreen(user: user)));
      await loaded(tester);
      await tester.tap(find.byIcon(Icons.receipt_long_outlined).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'retained filter');
      await tester.pump(const Duration(milliseconds: 350));
      await loaded(tester);
      final before = Map<String, int>.from(reads);
      for (final method in ['POST', 'PATCH', 'DELETE']) {
        await tester.runAsync(
          () => ApiClient.shared.send(
            http.Request(
              method,
              Uri.parse('http://localhost/api/v1/transactions/t1'),
            ),
          ),
        );
        await loaded(tester);
      }
      await tester.runAsync(
        () => ApiClient.shared.post(
          Uri.parse('http://localhost/api/v1/wallets/transfer'),
          body: '{}',
        ),
      );
      await loaded(tester);
      for (final endpoint in [
        'wallets',
        'transactions',
        'budgets',
        'reports/summary',
      ]) {
        final path = '/api/v1/$endpoint';
        expect(reads[path]!, greaterThan(before[path]!));
      }
      expect(find.text('retained filter'), findsOneWidget);
    },
  );

  testWidgets(
    'onboarding validates opening balance and retries the same setup after outage',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var unavailable = true;
      final bodies = <Map<String, dynamic>>[];
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          if (request.url.path.endsWith('/onboarding')) {
            bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
            if (unavailable) return http.Response('unavailable', 503);
            return json({...user.toJson(), 'onboardingCompleted': true});
          }
          return fixture(request);
        }),
      );
      await tester.pumpWidget(app(OnboardingScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish setup'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a wallet name'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'My cash');
      await tester.enterText(find.byType(TextFormField).last, '-10');
      await tester.tap(find.text('Finish setup'));
      await tester.pumpAndSettle();
      expect(bodies, isEmpty);
      await tester.enterText(find.byType(TextFormField).last, '1250,50');
      await tester.tap(find.text('Finish setup'));
      await loaded(tester);
      expect(
        find.text(
          'The service is temporarily unavailable. Please try again later.',
        ),
        findsOneWidget,
      );
      unavailable = false;
      await tester.tap(find.text('Finish setup'));
      await loaded(tester);
      expect(bodies[0], {
        'walletName': 'My cash',
        'baseCurrency': 'USD',
        'openingBalance': 1250.5,
      });
      expect(bodies[1], bodies[0]);
      expect(find.byType(HomeScreen), findsOneWidget);
    },
  );
}
