import 'package:flutter_localizations/flutter_localizations.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_app/core/network/api_client.dart';
import 'package:frontend_app/core/services/amount_privacy.dart';
import 'package:frontend_app/core/services/storage_service.dart';
import 'package:frontend_app/data/models/group_model.dart';
import 'package:frontend_app/presentation/screens/groups_screen.dart';
import 'package:frontend_app/presentation/screens/group_detail_screen.dart';
import 'package:frontend_app/presentation/widgets/group_form_dialog.dart';

Map<String, dynamic> fixture({String role = 'MEMBER'}) => {
  'id': 'group-1',
  'name': 'Family test',
  'currency': 'VND',
  'ownerId': role == 'OWNER' ? 'u1' : 'u2',
  'members': <Map<String, dynamic>>[
    {
      'id': 'm1',
      'userId': 'u1',
      'name': 'Alice',
      'role': role,
      'balance': '-30.50',
    },
    {
      'id': 'm2',
      'userId': 'u2',
      'name': 'Bob',
      'role': role == 'OWNER' ? 'MEMBER' : 'OWNER',
      'balance': '30.50',
    },
  ],
  'wallets': [
    {
      'id': 'w1',
      'name': 'Shared fund',
      'balance': '100.00',
      'contributions': [],
    },
  ],
  'budgets': [],
  'expenses': [],
  'settlements': [],
  'suggestions': [
    {'fromMemberId': 'm1', 'toMemberId': 'm2', 'amount': 30.5},
  ],
  'activities': [],
};

Widget app(Widget screen) => AmountPrivacyScope(
  child: MaterialApp(
    locale: const Locale('vi'),
    supportedLocales: const [Locale('vi'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: screen,
  ),
);
Widget dialogHost(Widget dialog) => app(
  Builder(
    builder: (context) => Scaffold(
      body: TextButton(
        onPressed: () =>
            showDialog<void>(context: context, builder: (_) => dialog),
        child: const Text('Open'),
      ),
    ),
  ),
);

Future<void> pumpLoaded(WidgetTester tester) async {
  // Secure-storage mock calls complete on the real async event loop.
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

http.Response response(Object data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ApiClient original;
  setUp(() async {
    original = ApiClient.shared;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await StorageService.clearAuthData();
    await StorageService.saveSession('access', 'refresh');
    AmountPrivacy.hidden.value = false;
  });
  tearDown(() {
    ApiClient.shared.close();
    ApiClient.shared = original;
    AmountPrivacy.hidden.value = false;
  });

  test('parses decimal balances and preserves removed members for settlement history', () {
    final data = fixture();
    (data['members'] as List).add({
      'id': 'm3',
      'userId': null,
      'name': 'Former member',
      'role': 'MEMBER',
      'balance': 0,
      'removedAt': '2026-12-03T00:00:00Z',
    });
    final group = GroupDetail.fromJson(data);
    expect(group.me('u1').balance, -30.5);
    expect(group.member('m3').active, false);
    expect(groupAmount(group.wallets.first['balance']), 100);
  });

  testWidgets(
    'empty state and create form validate before posting, on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var created = false;
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          if (request.method == 'POST') {
            final body = jsonDecode(request.body);
            expect(body, {'name': 'Family', 'currency': 'VND'});
            created = true;
            return response({'id': 'g1'}, 201);
          }
          return response(
            request.url.path.endsWith('/invitations') || !created
                ? []
                : [
                    {
                      'id': 'g1',
                      'name': 'Family',
                      'currency': 'VND',
                      'ownerId': 'u1',
                    },
                  ],
          );
        }),
      );
      await tester.pumpWidget(app(const GroupsScreen(userId: 'u1')));
      await pumpLoaded(tester);
      expect(find.textContaining('Bạn chưa tham gia nhóm nào'), findsOneWidget);
      await tester.tap(find.text('Tạo nhóm'));
      await pumpLoaded(tester);
      await tester.tap(find.text('Lưu'));
      await pumpLoaded(tester);
      expect(created, false);
      expect(find.text('Vui lòng nhập thông tin'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'Family');
      await tester.tap(find.text('Lưu'));
      await pumpLoaded(tester);
      expect(created, true);
      expect(find.text('Family'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('member controls respect permissions and amount privacy', (
    tester,
  ) async {
    ApiClient.shared = ApiClient(
      inner: MockClient((_) async => response(fixture())),
    );
    await tester.pumpWidget(
      app(const GroupDetailScreen(groupId: 'group-1', userId: 'u1')),
    );
    await pumpLoaded(tester);
    expect(find.text('100 VND'), findsOneWidget);
    expect(find.text('Tạo ví'), findsNothing);
    expect(find.text('Đặt ngân sách'), findsNothing);
    expect(find.text('Mời'), findsNothing);
    AmountPrivacy.hidden.value = true;
    await pumpLoaded(tester);
    expect(find.text('100 VND'), findsNothing);
    expect(find.text('•••••• VND'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('revocation response clears previously displayed group data', (
    tester,
  ) async {
    var revoked = false;
    ApiClient.shared = ApiClient(
      inner: MockClient(
        (_) async => revoked
            ? response({'message': 'Access revoked'}, 404)
            : response(fixture()),
      ),
    );
    await tester.pumpWidget(
      app(const GroupDetailScreen(groupId: 'group-1', userId: 'u1')),
    );
    await pumpLoaded(tester);
    expect(find.text('Shared fund'), findsOneWidget);
    revoked = true;
    await tester.tap(find.byTooltip('Làm mới'));
    await pumpLoaded(tester);
    expect(find.text('Shared fund'), findsNothing);
    expect(find.text('Family test'), findsNothing);
    expect(find.text('Access revoked'), findsOneWidget);
    expect(find.text('Thêm chi phí'), findsNothing);
  });

  testWidgets(
    'uncertain contribution retries the same request and locks its amount',
    (tester) async {
      final bodies = <Map<String, dynamic>>[];
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          if (bodies.length == 1) throw http.ClientException('Connection lost');
          return response({'id': 'contribution-1'}, 201);
        }),
      );
      final group = GroupDetail.fromJson(fixture());
      await tester.pumpWidget(
        dialogHost(
          GroupFormDialog(
            action: GroupAction.contribute,
            group: group,
            resource: group.wallets.first,
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await pumpLoaded(tester);
      await tester.enterText(find.byType(TextFormField), '25.50');
      await tester.tap(find.text('Lưu'));
      await pumpLoaded(tester);
      expect(find.textContaining('Chưa nhận được xác nhận'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(find.byType(TextFormField)).enabled,
        false,
      );
      await tester.tap(find.text('Thử lại'));
      await pumpLoaded(tester);
      expect(bodies, hasLength(2));
      expect(bodies[1], bodies[0]);
      expect(bodies[0]['amount'], 25.5);
      expect(bodies[0]['requestId'], matches(RegExp(r'^[a-f0-9-]{36}$')));
    },
  );

  testWidgets(
    'personal expense sends selected members and an exact calendar date',
    (tester) async {
      Map<String, dynamic>? body;
      ApiClient.shared = ApiClient(
        inner: MockClient((request) async {
          body = jsonDecode(request.body);
          return response({'id': 'expense-1'}, 201);
        }),
      );
      await tester.pumpWidget(
        dialogHost(
          GroupFormDialog(
            action: GroupAction.expense,
            group: GroupDetail.fromJson(fixture()),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await pumpLoaded(tester);
      await tester.enterText(find.byType(TextFormField).at(0), 'Groceries');
      await tester.enterText(find.byType(TextFormField).at(1), '90');
      await tester.tap(find.text('Lưu'));
      await pumpLoaded(tester);
      expect(body!['memberIds'], ['m1', 'm2']);
      expect(body!['amount'], 90);
      expect(body!.containsKey('walletId'), false);
      final date = DateTime.parse(body!['expenseDate']);
      expect(date.hour, 0);
      expect(date.isUtc, true);
      expect(tester.takeException(), isNull);
    },
  );
}
