import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_app/core/network/api_client.dart';
import 'package:frontend_app/core/services/app_preferences.dart';
import 'package:frontend_app/core/services/amount_privacy.dart';
import 'package:frontend_app/core/services/storage_service.dart';
import 'package:frontend_app/core/theme/app_theme.dart';
import 'package:frontend_app/data/models/user_model.dart';
import 'package:frontend_app/presentation/screens/admin_portal_screen.dart';
import 'package:frontend_app/presentation/screens/home_screen.dart';
import 'package:frontend_app/presentation/screens/requests_screen.dart';
import 'package:frontend_app/presentation/admin/admin_rates.dart';
import 'package:frontend_app/presentation/admin/admin_audit.dart';
import 'package:frontend_app/presentation/admin/admin_change_history.dart';
import 'package:frontend_app/presentation/admin/admin_widgets.dart';
import 'package:frontend_app/presentation/admin/admin_user_details.dart';
import 'package:frontend_app/data/models/admin_models.dart';
import 'package:frontend_app/data/services/admin_api_service.dart';

const _previewEnabled = bool.fromEnvironment('ADMIN_PREVIEW');
const _permissions = [
  'requests:read',
  'requests:manage',
  'overview:read',
  'monitoring:read',
  'users:read',
  'users:manage',
  'categories:read',
  'categories:manage',
  'rates:manage',
  'audit:read',
];

http.Response response(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

class PortalFixture {
  bool requestsDenied = false;
  final requests = <Map<String, dynamic>>[
    for (var i = 0; i < 23; i++)
      {
        'id': 'request-$i',
        'userId': 'member',
        'type': i == 22 ? 'DATA_EXPORT' : 'SUPPORT',
        'subject': 'Request fixture $i',
        'status': 'OPEN',
        'description': 'Private description fixture $i',
        'response': null,
        'assignedToId': null,
        'version': 1,
        'createdAt': '2026-12-07T08:00:00Z',
        'updatedAt': '2026-12-07T08:00:00Z',
      },
  ];
  String role = 'SUPER_ADMIN';
  bool allowed = true, uncertain = false, unavailable = false;
  bool conflict = false;
  Completer<http.Response>? pendingUsers;
  final monitoringRuns = <Map<String, dynamic>>[
    for (var i = 0; i < 23; i++)
      {
        'id': 'run-$i',
        'source': i == 22 ? 'CSV_IMPORT' : 'RECURRING',
        'status': i == 22 ? 'SUCCEEDED' : 'PARTIAL',
        'startedAt': '2026-12-06T08:00:00Z',
        'finishedAt': '2026-12-06T08:00:01Z',
        'processed': 2,
        'skipped': i == 22 ? 0 : 1,
        'failed': 0,
        'errorCode': i == 22 ? null : 'INSUFFICIENT_BALANCE',
      },
  ];
  final calls = <http.Request>[];
  final writes = <Map<String, dynamic>>[];
  final users = <Map<String, dynamic>>[
    for (final row in [
      ('self', 'Operator fixture', 'SUPER_ADMIN'),
      ('member', 'Member fixture', 'USER'),
      ('other', 'Other admin fixture', 'ADMIN'),
    ])
      {
        'id': row.$1,
        'fullName': row.$2,
        'email': '${row.$1}@example.invalid',
        'role': row.$3,
        'status': 'ACTIVE',
        'emailVerified': true,
        'twoFactorEnabled': row.$1 == 'self',
        'createdAt': '2026-12-01T08:00:00Z',
        'updatedAt': '2026-12-01T08:00:00Z',
      },
  ];
  final categories = <Map<String, dynamic>>[
    {
      'id': 'root',
      'userId': null,
      'name': 'Food template',
      'icon': 'restaurant',
      'color': '#0369A1',
      'type': 'EXPENSE',
      'parentId': null,
      'isArchived': false,
      'updatedAt': '2026-12-05T08:00:00Z',
    },
    {
      'id': 'child',
      'userId': null,
      'name': 'Coffee template',
      'icon': 'category',
      'color': '#16A34A',
      'type': 'EXPENSE',
      'parentId': 'root',
      'parent': {'id': 'root', 'name': 'Food template'},
      'isArchived': false,
      'updatedAt': '2026-12-05T08:00:00Z',
    },
  ];
  final rates = <Map<String, dynamic>>[
    {
      'id': 'rate',
      'fromCurrency': 'USD',
      'toCurrency': 'VND',
      'rate': 25000.123456,
      'effectiveDate': '2026-12-05',
      'updatedAt': '2026-12-05T08:00:00Z',
    },
  ];
  final events = <Map<String, dynamic>>[
    {
      'id': 'e1',
      'actorId': 'self',
      'actorRole': 'SUPER_ADMIN',
      'targetType': 'USER',
      'targetId': 'member',
      'action': 'USER_ROLE_CHANGED',
      'reason': 'Approved access review',
      'before': {'role': 'USER'},
      'after': {'role': 'ADMIN'},
      'createdAt': '2026-12-05T08:30:00Z',
    },
  ];
  Map<String, dynamic> page(
    List<Map<String, dynamic>> records,
    http.Request request,
  ) {
    final page = int.parse(request.url.queryParameters['page'] ?? '1');
    final limit = int.parse(request.url.queryParameters['limit'] ?? '20');
    return {
      'success': true,
      'data': records.skip((page - 1) * limit).take(limit).toList(),
      'meta': {
        'page': page,
        'limit': limit,
        'total': records.length,
        'totalPages': (records.length / limit).ceil(),
      },
    };
  }

  Future<http.Response> handle(http.Request request) async {
    calls.add(request);
    final path = request.url.path.replaceFirst('/api/v1/', ''),
        query = request.url.queryParameters;
    if (path == 'requests' ||
        path.startsWith('requests/') ||
        path == 'admin/requests' ||
        path.startsWith('admin/requests/')) {
      final listPath = path == 'requests' || path == 'admin/requests';
      if (requestsDenied) {
        return response({'message': 'Vui lòng đăng nhập lại'}, 403);
      }
      if (listPath && request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        writes.add(body);
        requests.insert(0, {...requests.first, ...body, 'id': 'new-request'});
        return response({'data': requests.first}, 201);
      }
      if (!listPath) {
        final row = requests.firstWhere(
          (row) => row['id'] == path.split('/').last,
        );
        if (request.method == 'PATCH') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          writes.add(body);
          if (conflict) {
            return response({
              'message':
                  'Yêu cầu đã thay đổi. Tải lại dữ liệu trước khi tiếp tục.',
            }, 409);
          }
          row['status'] = body['status'];
          row['version'] = (row['version'] as int) + 1;
          if (body['response'] != null) row['response'] = body['response'];
          if (body['takeOwnership'] == true) row['assignedToId'] = 'self';
        }
        return response({'data': row});
      }
      return response(
        page(
          requests
              .where(
                (row) =>
                    (query['type'] == null || row['type'] == query['type']) &&
                    (query['status'] == null ||
                        row['status'] == query['status']) &&
                    (query['assignment'] == null ||
                        (query['assignment'] == 'mine'
                            ? row['assignedToId'] == 'self'
                            : row['assignedToId'] == null)),
              )
              .toList(),
          request,
        ),
      );
    }
    if (path == 'admin/me') {
      return allowed
          ? response({
              'data': {
                'id': 'self',
                'role': role,
                'permissions': [
                  ..._permissions,
                  if (role == 'SUPER_ADMIN') 'roles:manage',
                ],
              },
            })
          : response({
              'message': 'Không có quyền thực hiện thao tác quản trị này',
            }, 403);
    }
    if (path.startsWith('admin/') && !allowed) {
      return response({
        'message': 'Không có quyền thực hiện thao tác quản trị này',
      }, 403);
    }
    if (path == 'admin/overview') {
      return unavailable
          ? response({'message': 'Unavailable'}, 503)
          : response({
              'data': {
                'users': 1284,
                'activeUsers': 1240,
                'suspendedUsers': 44,
                'admins': 3,
                'wallets': 2548,
                'transactions': 18640,
                'systemCategories': 24,
              },
            });
    }
    if (path == 'admin/monitoring') {
      return response({
        'data': {
          'generatedAt': '2026-12-06T08:40:00Z',
          'runs': {'PARTIAL': 22, 'SUCCEEDED': 1},
          'recurring': {'due': 3, 'active': 4, 'paused': 1},
          'deliveryAttention': 1,
          'jobs': [
            {
              'source': 'RECURRING',
              'health': 'STALE',
              'intervalSeconds': 3600,
              'latestRun': monitoringRuns.first,
            },
            {
              'source': 'NOTIFICATIONS',
              'health': 'UNOBSERVED',
              'intervalSeconds': 60,
              'latestRun': null,
            },
          ],
        },
      });
    }
    if (path == 'admin/monitoring/runs') {
      return response(
        page(
          monitoringRuns
              .where(
                (run) =>
                    (query['source'] == null ||
                        run['source'] == query['source']) &&
                    (query['status'] == null ||
                        run['status'] == query['status']) &&
                    (query['attention'] != 'true' ||
                        ['FAILED', 'PARTIAL'].contains(run['status'])) &&
                    (query['kind'] != 'sync' ||
                        [
                          'NOTIFICATIONS',
                          'CSV_IMPORT',
                          'BACKUP_RESTORE',
                        ].contains(run['source'])) &&
                    (query['kind'] != 'jobs' ||
                        ['RECURRING', 'NOTIFICATIONS'].contains(run['source'])),
              )
              .toList(),
          request,
        ),
      );
    }
    if (path == 'admin/monitoring/recurring') {
      return response(
        page([
          {
            'id': 'schedule-fixture',
            'frequency': 'MONTHLY',
            'isActive': true,
            'isDue': true,
            'nextExecutionDate': '2026-12-01T08:00:00Z',
            'endDate': null,
          },
        ], request),
      );
    }
    if (path == 'admin/monitoring/deliveries') {
      return response(
        page([
          {
            'id': 'delivery-fixture',
            'status': 'UNKNOWN',
            'attempts': 1,
            'attemptedAt': '2026-12-06T08:00:00Z',
            'nextAttemptAt': '2026-12-06T08:01:00Z',
            'event': {
              'category': 'ENTRY',
              'scheduledFor': '2026-12-06T08:00:00Z',
            },
          },
        ], request),
      );
    }
    if (path == 'admin/operations') {
      final days = int.parse(query['days'] ?? '7');
      return response({
        'data': {
          'generatedAt': '2026-12-05T08:40:00Z',
          'days': days,
          'timeZone': 'UTC',
          'summary': {
            'validSessions': 328,
            'newUsers': 52,
            'adminActions': 18,
            'unverifiedUsers': 16,
            'mfaEnabledUsers': 620,
            'recurringDue': 3,
          },
          'deliveries': {
            'pending': 12,
            'sending': 2,
            'sent': 148,
            'local': 64,
            'skipped': 4,
            'attention': 3,
            'other': 0,
          },
          'series': [
            for (var i = 0; i < days; i++)
              {
                'day': DateTime(
                  2026,
                  12,
                  6 - days + i,
                ).toIso8601String().substring(0, 10),
                'newUsers': [4, 8, 6, 12, 7, 10, 5][i % 7],
                'adminActions': [1, 3, 2, 4, 1, 5, 2][i % 7],
              },
          ],
        },
      });
    }
    if (path == 'admin/users' && request.method == 'GET') {
      if (pendingUsers != null) return pendingUsers!.future;
      final filtered = users
          .where(
            (item) =>
                (query['role'] == null || item['role'] == query['role']) &&
                (query['status'] == null ||
                    item['status'] == query['status']) &&
                (query['verified'] == null ||
                    item['emailVerified'].toString() == query['verified']) &&
                '${item['fullName']} ${item['email']}'.toLowerCase().contains(
                  (query['search'] ?? '').toLowerCase(),
                ),
          )
          .toList();
      return response(page(filtered, request));
    }
    if (path.startsWith('admin/users/')) {
      final parts = path.split('/'),
          item = users.firstWhere((row) => row['id'] == parts[2]);
      if (request.method == 'GET') return response({'data': item});
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      writes.add({'path': path, ...body});
      if (uncertain) throw http.ClientException('fixture offline');
      if (conflict) {
        return response({
          'message':
              'Tài khoản đã thay đổi. Tải lại dữ liệu trước khi tiếp tục.',
        }, 409);
      }
      if (body['fullName'] != null) item['fullName'] = body['fullName'];
      if (body['role'] != null) item['role'] = body['role'];
      if (body['status'] != null) {
        events.insert(0, {
          'id': 'status-${events.length}',
          'action': 'USER_STATUS_CHANGED',
          'actorId': 'self',
          'actorRole': role,
          'targetType': 'USER',
          'targetId': item['id'],
          'reason': body['reason'],
          'before': {'status': item['status']},
          'after': {'status': body['status']},
          'createdAt': '2026-12-05T08:31:00Z',
        });
        item['status'] = body['status'];
      }
      return response({'success': true, 'data': item});
    }
    if (path == 'admin/categories' && request.method == 'GET') {
      final filtered = categories
          .where(
            (row) =>
                (query['type'] == null || row['type'] == query['type']) &&
                (query['archived'] == null ||
                    row['isArchived'].toString() == query['archived']) &&
                (query['rootOnly'] != 'true' || row['parentId'] == null) &&
                '${row['name']}'.toLowerCase().contains(
                  (query['search'] ?? '').toLowerCase(),
                ),
          )
          .toList();
      return response(page(filtered, request));
    }
    if (path.startsWith('admin/categories')) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      writes.add({'path': path, ...body});
      if (uncertain) throw http.ClientException('fixture offline');
      if (conflict) {
        return response({
          'message': 'Danh mục đã thay đổi. Vui lòng tải lại dữ liệu.',
        }, 409);
      }
      if (request.method == 'POST') {
        categories.add({
          'id': 'new',
          'userId': null,
          'parentId': null,
          'isArchived': false,
          ...body,
        });
      } else {
        categories
            .firstWhere((row) => row['id'] == path.split('/').last)
            .addAll(body);
      }
      return response({
        'success': true,
        'data': categories.last,
      }, request.method == 'POST' ? 201 : 200);
    }
    if (path == 'admin/audit-logs') {
      return response(
        page(
          events
              .where(
                (row) =>
                    (query['targetType'] == null ||
                        row['targetType'] == query['targetType']) &&
                    (query['targetId'] == null ||
                        row['targetId'] == query['targetId']) &&
                    (query['actorId'] == null ||
                        row['actorId'] == query['actorId']) &&
                    (query['action'] == null ||
                        row['action'] == query['action']) &&
                    (query['actorRole'] == null ||
                        row['actorRole'] == query['actorRole']),
              )
              .toList(),
          request,
        ),
      );
    }
    if (path == 'admin/exchange-rates') {
      if (request.method == 'POST') {
        writes.add({
          'path': path,
          ...jsonDecode(request.body) as Map<String, dynamic>,
        });
        if (uncertain) throw http.ClientException('fixture offline');
        if (conflict) {
          return response({
            'message': 'Tỷ giá đã thay đổi. Vui lòng tải lại dữ liệu.',
          }, 409);
        }
        return response({'success': true});
      }
      return response(
        page(
          rates
              .where(
                (row) =>
                    (query['from'] == null ||
                        row['fromCurrency'] == query['from']) &&
                    (query['to'] == null || row['toCurrency'] == query['to']) &&
                    (query['startDate'] == null ||
                        (row['effectiveDate'] as String).compareTo(
                              query['startDate']!,
                            ) >=
                            0) &&
                    (query['endDate'] == null ||
                        (row['effectiveDate'] as String).compareTo(
                              query['endDate']!,
                            ) <=
                            0),
              )
              .toList(),
          request,
        ),
      );
    }
    if (path == 'reports/summary') {
      return response({
        'data': {
          'totalIncome': 0,
          'totalExpense': 0,
          'netSavings': 0,
          'categoryBreakdown': [],
        },
      });
    }
    return response({'data': [], 'netWorth': 0});
  }
}

Widget app({
  Widget child = const AdminPortalScreen(),
  double scale = 1,
  String language = 'en',
}) {
  var theme = appTheme(Brightness.light);
  if (_previewEnabled) {
    theme = theme.copyWith(
      textTheme: theme.textTheme.apply(fontFamily: 'AdminPreview'),
    );
  }
  return MaterialApp(
    theme: theme,
    locale: Locale(language),
    supportedLocales: const [Locale('vi'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, widget) => RepaintBoundary(
      key: const ValueKey('admin-preview'),
      child: MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: AmountPrivacyScope(child: widget!),
      ),
    ),
    home: child,
  );
}

Future<void> loaded(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 10),
  );
}

Future<void> section(WidgetTester tester, String label) async {
  if (find.byType(DrawerButton).evaluate().isNotEmpty) {
    await tester.tap(find.byType(DrawerButton).first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.widgetWithText(ListTile, label),
      120,
      scrollable: find
          .descendant(
            of: find.byType(Drawer),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
  }
  await tester.tap(find.widgetWithText(ListTile, label).hitTestable().first);
  await loaded(tester);
  expect(find.widgetWithText(AdminSectionTitle, label), findsOneWidget);
}

Future<void> screenshot(WidgetTester tester, String name) async {
  if (!_previewEnabled) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('admin-preview')),
  );
  await tester.runAsync(() async {
    final picture = await boundary.toImage(pixelRatio: 1);
    final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
    final file = File('${Directory.systemTemp.path}/finance-admin-$name.png');
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    picture.dispose();
    debugPrint('ADMIN_PREVIEW: ${file.path}');
  });
}

void main() {
  test(
    'administrative responses are discarded when the signed-in session changes',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      await StorageService.saveSession('old-access', 'old-refresh');
      final pending = Completer<http.Response>();
      final started = Completer<void>();
      ApiClient.shared = ApiClient(
        inner: MockClient((request) {
          started.complete();
          return pending.future;
        }),
      );
      final read = AdminApiService.request('admin/overview');
      await started.future;
      await StorageService.clearAuthData();
      await StorageService.saveSession('new-access', 'new-refresh');
      pending.complete(
        response({
          'data': {'users': 1},
        }),
      );
      await expectLater(
        read,
        throwsA(
          isA<AdminApiException>().having(
            (error) => error.status,
            'status',
            401,
          ),
        ),
      );
    },
  );
  late PortalFixture fixture;
  setUpAll(() async {
    if (_previewEnabled) {
      await (FontLoader('AdminPreview')..addFont(
            Future.value(
              ByteData.sublistView(
                File('C:/Windows/Fonts/arial.ttf').readAsBytesSync(),
              ),
            ),
          ))
          .load();
      await (FontLoader('MaterialIcons')..addFont(
            Future.value(
              ByteData.sublistView(
                File(
                  'C:/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
                ).readAsBytesSync(),
              ),
            ),
          ))
          .load();
    }
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await StorageService.saveSession('fixture-access', 'fixture-refresh');
    await AppPreferences.shared.load();
    await AppPreferences.shared.setLanguage('en');
    AmountPrivacy.hidden.value = false;
    ApiClient.onSessionExpired = null;
    fixture = PortalFixture();
    ApiClient.shared = ApiClient(inner: MockClient(fixture.handle));
  });
  tearDown(() {
    ApiClient.shared.close();
    AmountPrivacy.hidden.value = false;
    ApiClient.onSessionExpired = null;
  });

  test(
    'audit queries preserve UTC date boundaries and exact filters',
    () async {
      await AdminApiService.audit(
        page: 2,
        actorId: ' self ',
        targetId: ' member ',
        targetType: 'USER',
        action: 'USER_ROLE_CHANGED',
        actorRole: 'SUPER_ADMIN',
        startDate: '2026-12-01',
        endDate: '2026-12-07',
        sort: 'oldest',
      );
      expect(
        fixture.calls.last.url.queryParameters,
        containsPair('startDate', '2026-12-01'),
      );
      expect(
        fixture.calls.last.url.queryParameters,
        containsPair('endDate', '2026-12-07'),
      );
      expect(
        fixture.calls.last.url.queryParameters,
        containsPair('actorId', 'self'),
      );
      expect(
        fixture.calls.last.url.queryParameters,
        containsPair('targetId', 'member'),
      );
      expect(
        fixture.calls.last.url.queryParameters,
        containsPair('action', 'USER_ROLE_CHANGED'),
      );
      expect(
        fixture.calls.last.url.queryParameters,
        containsPair('actorRole', 'SUPER_ADMIN'),
      );
      expect(
        fixture.calls.last.url.queryParameters,
        containsPair('sort', 'oldest'),
      );
    },
  );
  testWidgets('audit filters reset pagination and reset visible controls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    fixture.events.addAll([
      for (var i = 0; i < 22; i++) {...fixture.events.first, 'id': 'extra-$i'},
    ]);
    await tester.pumpWidget(
      app(
        child: Scaffold(
          body: AdminAudit(revision: 0, onAccessError: (_) async => false),
        ),
      ),
    );
    await loaded(tester);
    await tester.ensureVisible(find.text('Next'));
    await tester.tap(find.text('Next'));
    await loaded(tester);
    expect(fixture.calls.last.url.queryParameters['page'], '2');
    await tester.ensureVisible(find.text('All actions'));
    await tester.tap(find.text('All actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Account role changed').last);
    await loaded(tester);
    expect(fixture.calls.last.url.queryParameters['page'], '1');
    expect(
      fixture.calls.last.url.queryParameters['action'],
      'USER_ROLE_CHANGED',
    );
    await tester.tap(find.text('All roles'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SUPER_ADMIN').last);
    await loaded(tester);
    expect(fixture.calls.last.url.queryParameters['actorRole'], 'SUPER_ADMIN');
    await tester.tap(find.text('Newest first'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oldest first').last);
    await loaded(tester);
    expect(fixture.calls.last.url.queryParameters['sort'], 'oldest');
    await tester.tap(find.text('Reset'));
    await loaded(tester);
    expect(find.text('All actions'), findsOneWidget);
    expect(find.text('All roles'), findsOneWidget);
    expect(find.text('Newest first'), findsOneWidget);
    expect(
      fixture.calls.last.url.queryParameters.containsKey('action'),
      isFalse,
    );
    expect(
      fixture.calls.last.url.queryParameters.containsKey('actorRole'),
      isFalse,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'target history paginates and shows before/after on a small screen',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      fixture.events.addAll([
        for (var i = 0; i < 6; i++) {...fixture.events.first, 'id': 'extra-$i'},
      ]);
      await tester.pumpWidget(
        app(
          scale: 1.8,
          child: AdminChangeHistory(
            targetType: 'USER',
            targetId: 'member',
            onAccessError: (_) async => false,
          ),
        ),
      );
      await loaded(tester);
      await tester.tap(find.text('Account role changed').first);
      await tester.pumpAndSettle();
      expect(find.text('Event ID: e1'), findsOneWidget);
      expect(find.text('Before'), findsOneWidget);
      expect(find.text('After'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await screenshot(tester, 'audit-history-mobile');
      await tester.ensureVisible(find.text('Next'));
      await tester.tap(find.text('Next'));
      await loaded(tester);
      final query = fixture.calls.last.url.queryParameters;
      expect(query['targetType'], 'USER');
      expect(query['targetId'], 'member');
      expect(query['page'], '2');
      expect(query['limit'], '5');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'entity history links scope results and remove dialogs on access loss',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      fixture.events.addAll([
        for (var i = 0; i < 7; i++)
          {
            ...fixture.events.first,
            'id': 'category-$i',
            'targetType': 'CATEGORY',
            'targetId': 'root',
            'action': 'SYSTEM_CATEGORY_UPDATED',
          },
      ]);
      await tester.pumpWidget(app());
      await loaded(tester);
      await section(tester, 'Exchange rates');
      await tester.tap(find.text('Change history'));
      await loaded(tester);
      expect(
        fixture.calls.last.url.queryParameters['targetType'],
        'EXCHANGE_RATE',
      );
      expect(fixture.calls.last.url.queryParameters['targetId'], 'rate');
      expect(find.text('No matching activity.'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await section(tester, 'Support and personal data');
      await tester.tap(find.text('Request fixture 0'));
      await loaded(tester);
      await tester.tap(find.text('Change history'));
      await loaded(tester);
      expect(
        fixture.calls.last.url.queryParameters['targetType'],
        'SERVICE_REQUEST',
      );
      expect(fixture.calls.last.url.queryParameters['targetId'], 'request-0');
      await tester.tap(find.text('Close').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await section(tester, 'System categories');
      await tester.tap(find.text('Change history').first);
      await loaded(tester);
      expect(fixture.calls.last.url.queryParameters['targetType'], 'CATEGORY');
      expect(fixture.calls.last.url.queryParameters['targetId'], 'root');
      fixture.allowed = false;
      await tester.ensureVisible(find.text('Next').last);
      await tester.tap(find.text('Next').last);
      await loaded(tester);
      expect(find.byType(AdminChangeHistory), findsNothing);
      expect(find.text('Food template'), findsNothing);
      expect(
        find.text('You do not have permission for this administrative action'),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'request queue filters, paginates, responds and rejects stale writes',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app());
      await loaded(tester);
      await section(tester, 'Support and personal data');
      await tester.ensureVisible(find.text('Next').last);
      await tester.tap(find.text('Next').last);
      await loaded(tester);
      expect(find.text('Request fixture 22'), findsOneWidget);
      await tester.ensureVisible(
        find.widgetWithText(DropdownButtonFormField<String>, 'Request type'),
      );
      await tester.tap(
        find.widgetWithText(DropdownButtonFormField<String>, 'Request type'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Personal data export').last);
      await loaded(tester);
      expect(fixture.calls.last.url.queryParameters['page'], '1');
      await tester.tap(find.text('Request fixture 22'));
      await loaded(tester);
      expect(find.text('Private description fixture 22'), findsOneWidget);
      await tester.tap(find.text('Process request'));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .widgetWithText(DropdownButtonFormField<String>, 'Request status')
            .last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resolved').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Response to requester'),
        'Export instructions fixture',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason for change'),
        'Verified request review',
      );
      await tester.tap(find.text('Confirm'));
      await loaded(tester);
      expect(fixture.writes.last['expectedVersion'], 1);
      expect(fixture.writes.last['status'], 'RESOLVED');
      expect(find.text('Export instructions fixture'), findsOneWidget);
      await tester.tap(find.text('Reopen request'));
      await tester.pumpAndSettle();
      fixture.conflict = true;
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason for change'),
        'Reopen reviewed request',
      );
      await tester.tap(find.text('Confirm'));
      await loaded(tester);
      expect(
        find.text(
          'The request has changed. Reload the data before continuing.',
        ),
        findsOneWidget,
      );
      expect(fixture.writes.last['expectedVersion'], 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('users submit requests and read responses on small screens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    fixture.requests.removeRange(1, fixture.requests.length);
    await tester.pumpWidget(app(child: const RequestsScreen()));
    await loaded(tester);
    await tester.tap(find.text('Submit request'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Request subject'),
      'Help with synchronization',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Request description'),
      'The synchronization status needs checking.',
    );
    await tester.ensureVisible(find.text('Confirm'));
    await tester.tap(find.text('Confirm'));
    await loaded(tester);
    expect(fixture.writes.last['type'], 'SUPPORT');
    expect(
      fixture.writes.last['clientRequestId'],
      matches(RegExp(r'^[a-f0-9-]{36}$')),
    );
    expect(fixture.writes.last.containsKey('userId'), false);
    await tester.ensureVisible(find.text('Help with synchronization'));
    await tester.tap(find.text('Help with synchronization'));
    await loaded(tester);
    expect(
      find.text('The synchronization status needs checking.'),
      findsOneWidget,
    );
    expect(find.text('Process request'), findsNothing);
    fixture.requestsDenied = true;
    await tester.tap(find.widgetWithText(TextButton, 'Refresh'));
    await loaded(tester);
    expect(
      find.text('The synchronization status needs checking.'),
      findsNothing,
    );
    expect(find.text('Help with synchronization'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('request queue supports Vietnamese, large text and access loss', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    fixture.requests.removeRange(1, fixture.requests.length);
    await tester.pumpWidget(app(language: 'vi', scale: 1.6));
    await loaded(tester);
    await section(tester, 'Hỗ trợ và dữ liệu cá nhân');
    await tester.ensureVisible(find.text('Request fixture 0'));
    await tester.tap(find.text('Request fixture 0'));
    await loaded(tester);
    expect(find.text('Private description fixture 0'), findsOneWidget);
    fixture.allowed = false;
    await tester.ensureVisible(find.text('Xử lý yêu cầu'));
    await tester.tap(find.text('Xử lý yêu cầu'));
    await tester.pumpAndSettle();
    expect(find.byType(AdminMutationDialog), findsOneWidget);
    // The portal revalidates administrative access on app resume, including open forms.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await loaded(tester);
    expect(find.text('Private description fixture 0'), findsNothing);
    expect(
      find.text('Bạn không có quyền truy cập cổng quản trị'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'administrative navigation hints round trip while old profiles remain USER',
    () {
      expect(UserModel.fromJson({'id': 'old'}).canOpenAdmin, false);
      final user = UserModel(
        id: 'self',
        email: 'self@example.invalid',
        fullName: 'Operator',
        baseCurrency: 'VND',
        role: 'ADMIN',
        emailVerified: true,
      );
      expect(UserModel.fromJson(user.toJson()).canOpenAdmin, true);
      expect(
        UserModel.fromJson({...user.toJson(), 'status': 'SUSPENDED'})
            .canOpenAdmin,
        false,
      );
    },
  );
  testWidgets(
    'server gate blocks cached administrator hints before fetching dashboard data',
    (tester) async {
      fixture.allowed = false;
      await tester.pumpWidget(app());
      await loaded(tester);
      expect(
        find.text('You do not have access to the management portal'),
        findsOneWidget,
      );
      expect(
        fixture.calls.any((request) => request.url.path.endsWith('/overview')),
        false,
      );
      expect(find.byType(ListTile), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'Home exposes the portal only for verified administrative profiles',
    (tester) async {
      UserModel profile(String role) => UserModel(
        id: 'self',
        email: 'self@example.invalid',
        fullName: 'Operator',
        baseCurrency: 'VND',
        emailVerified: true,
        role: role,
      );
      await tester.pumpWidget(app(child: HomeScreen(user: profile('USER'))));
      await loaded(tester);
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      expect(find.text('Management portal'), findsNothing);
      Navigator.of(tester.element(find.text('Profile'))).pop();
      await loaded(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        app(child: HomeScreen(user: profile('SUPER_ADMIN'))),
      );
      await loaded(tester);
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Management portal'));
      await loaded(tester);
      expect(find.text('Total accounts'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  for (final width in [1400.0, 320.0]) {
    testWidgets('dashboard and all management sections fit width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, width < 600 ? 780 : 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app(scale: width < 600 ? 1.8 : 1));
      await loaded(tester);
      expect(find.text('Total accounts'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await screenshot(tester, width < 600 ? 'mobile' : 'desktop');
      for (final name in [
        'Accounts',
        'System monitoring',
        'System categories',
        'Exchange rates',
        'Admin audit log',
      ]) {
        await section(tester, name);
        expect(tester.takeException(), isNull);
        if (name == 'System monitoring') {
          await screenshot(
            tester,
            width < 600 ? 'monitoring-mobile' : 'monitoring-desktop',
          );
        }
        if (name == 'Admin audit log') {
          await screenshot(
            tester,
            width < 600 ? 'audit-mobile' : 'audit-desktop',
          );
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets(
    'monitoring paginates failures, filters synchronization and preserves filters',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app());
      await loaded(tester);
      await section(tester, 'System monitoring');
      expect(find.text('Delayed or interrupted'), findsOneWidget);
      expect(find.text('No observed runs yet'), findsWidgets);
      expect(
        find.text('Recurring schedules skipped due to insufficient balance.'),
        findsWidgets,
      );
      var request = fixture.calls.lastWhere(
        (call) => call.url.path.endsWith('monitoring/runs'),
      );
      expect(request.url.queryParameters['attention'], 'true');
      final next = find.widgetWithText(OutlinedButton, 'Next');
      await tester.ensureVisible(next);
      await tester.tap(next);
      await loaded(tester);
      request = fixture.calls.lastWhere(
        (call) => call.url.path.endsWith('monitoring/runs'),
      );
      expect(request.url.queryParameters['page'], '2');
      expect(find.text('22 records · Page 2/2'), findsOneWidget);
      final sync = find.byKey(const ValueKey('monitor-sync'));
      await tester.ensureVisible(sync);
      await tester.tap(sync);
      await loaded(tester);
      expect(find.text('Run ID: run-22'), findsOneWidget);
      final source = find.byKey(const ValueKey('monitor-source-sync'));
      await tester.ensureVisible(source);
      await tester.tap(source);
      await tester.pumpAndSettle();
      await tester.tap(find.text('CSV transaction import').last);
      await loaded(tester);
      request = fixture.calls.lastWhere(
        (call) => call.url.path.endsWith('monitoring/runs'),
      );
      expect(request.url.queryParameters, containsPair('source', 'CSV_IMPORT'));
      expect(request.url.queryParameters, containsPair('kind', 'sync'));
      expect(request.url.queryParameters, containsPair('page', '1'));
      await section(tester, 'Accounts');
      await section(tester, 'System monitoring');
      expect(find.byKey(const ValueKey('monitor-source-sync')), findsOneWidget);
      expect(find.text('Run ID: run-22'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('monitor-days')));
      await tester.tap(find.byKey(const ValueKey('monitor-days')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Last 30 days').last);
      await loaded(tester);
      request = fixture.calls.lastWhere(
        (call) => call.url.path.endsWith('monitoring/runs'),
      );
      expect(request.url.queryParameters, containsPair('days', '30'));
      expect(request.url.queryParameters, containsPair('source', 'CSV_IMPORT'));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'monitoring shows private schedule metadata and delivery issues on mobile',
    (tester) async {
      tester.view.physicalSize = const Size(320, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app(scale: 1.8));
      await loaded(tester);
      await section(tester, 'System monitoring');
      for (final tab in ['recurring', 'deliveries']) {
        final chip = find.byKey(ValueKey('monitor-$tab'));
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await loaded(tester);
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Delivery outcome unknown'), findsOneWidget);
      expect(find.text('Delivery ID: delivery-fixture'), findsOneWidget);
      final schedules = find.byKey(const ValueKey('monitor-recurring'));
      await tester.ensureVisible(schedules);
      await tester.tap(schedules);
      await loaded(tester);
      expect(find.text('Schedule ID: schedule-fixture'), findsOneWidget);
      final state = find.byKey(const ValueKey('monitor-recurring-state'));
      await tester.ensureVisible(state);
      await tester.tap(state);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Due').last);
      await loaded(tester);
      expect(
        fixture.calls
            .lastWhere((call) => call.url.path.endsWith('monitoring/recurring'))
            .url
            .queryParameters,
        containsPair('state', 'due'),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'monitoring localizes empty histories and clears data when access is lost',
    (tester) async {
      fixture.monitoringRuns.clear();
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      // Keep the summary fixture valid while serving an empty history.
      fixture.monitoringRuns.add({
        'id': 'success',
        'source': 'CSV_IMPORT',
        'status': 'SUCCEEDED',
        'startedAt': '2026-12-06T08:00:00Z',
        'finishedAt': null,
        'processed': 1,
        'skipped': 0,
        'failed': 0,
      });
      await tester.pumpWidget(app(language: 'vi'));
      await loaded(tester);
      await section(tester, 'Giám sát hệ thống');
      expect(find.text('Chưa có bản ghi giám sát phù hợp.'), findsOneWidget);
      fixture.allowed = false;
      await tester.tap(find.byTooltip('Làm mới'));
      await loaded(tester);
      expect(
        find.text('Bạn không có quyền truy cập cổng quản trị'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('monitor-runs')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'account filters and display-name edits preserve authentication fields',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      fixture.users[1]['emailVerified'] = false;
      await tester.pumpWidget(app());
      await loaded(tester);
      await section(tester, 'Accounts');
      await tester.tap(
        find.widgetWithText(
          DropdownButtonFormField<String>,
          'Email verification',
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unverified').last);
      await loaded(tester);
      await tester.tap(
        find.widgetWithText(DropdownButtonFormField<String>, 'Account order'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Name A–Z').last);
      await loaded(tester);
      final query = fixture.calls
          .lastWhere((r) => r.url.path.endsWith('/admin/users'))
          .url
          .queryParameters;
      expect(query, containsPair('verified', 'false'));
      expect(query, containsPair('sort', 'name_asc'));
      await tester.tap(find.byTooltip('Actions for Member fixture'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit display name'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Display name'),
        '  Corrected member  ',
      );
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(fixture.writes, isEmpty);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason for change'),
        'Correct support record',
      );
      await tester.tap(find.text('Confirm'));
      await loaded(tester);
      expect(
        fixture.writes.single,
        containsPair('fullName', 'Corrected member'),
      );
      expect(
        fixture.writes.single,
        containsPair('expectedUpdatedAt', '2026-12-01T08:00:00.000Z'),
      );
      expect(fixture.writes.single.containsKey('email'), false);
      expect(fixture.users[1]['email'], 'member@example.invalid');
      await section(tester, 'Operations overview');
      await section(tester, 'Accounts');
      expect(find.text('Corrected member'), findsOneWidget);
      expect(
        fixture.calls
            .lastWhere((r) => r.url.path.endsWith('/admin/users'))
            .url
            .queryParameters['verified'],
        'false',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'suspension and reactivation record the reason and appear in account history',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app());
      await loaded(tester);
      await section(tester, 'Accounts');
      await tester.tap(find.byTooltip('Actions for Member fixture'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suspend account'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason for change'),
        'Review requested by support',
      );
      await tester.tap(find.text('Confirm'));
      await loaded(tester);
      expect(fixture.writes.single, containsPair('status', 'SUSPENDED'));
      expect(fixture.writes.single, containsPair('expectedStatus', 'ACTIVE'));
      await tester.tap(find.byTooltip('Actions for Member fixture'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Account details'));
      await loaded(tester);
      final historyTitle = find.text('Account action history');
      await tester.ensureVisible(historyTitle);
      await tester.pumpAndSettle();
      expect(
        fixture.calls.any(
          (r) =>
              r.url.path.endsWith('/admin/audit-logs') &&
              r.url.queryParameters['targetId'] == 'member',
        ),
        true,
      );
      expect(find.text('Reason: Review requested by support'), findsOneWidget);
      final activate = find.widgetWithText(
        OutlinedButton,
        'Reactivate account',
      );
      await tester.ensureVisible(activate);
      await tester.tap(activate);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason for change'),
        'Support review complete',
      );
      await tester.tap(find.text('Confirm'));
      await loaded(tester);
      expect(fixture.writes.last, containsPair('expectedStatus', 'SUSPENDED'));
      expect(fixture.writes.last, containsPair('status', 'ACTIVE'));
      expect(fixture.users[1]['status'], 'ACTIVE');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'stale account actions must reload instead of resubmitting a conflicting write',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      fixture.conflict = true;
      await tester.pumpWidget(app());
      await loaded(tester);
      await section(tester, 'Accounts');
      await tester.tap(find.byTooltip('Actions for Member fixture'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suspend account'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason for change'),
        'Review support ticket',
      );
      await tester.tap(find.text('Confirm'));
      await loaded(tester);
      expect(
        find.text(
          'The account has changed. Reload the data before continuing.',
        ),
        findsOneWidget,
      );
      expect(find.text('Confirm'), findsNothing);
      expect(fixture.users[1]['status'], 'ACTIVE');
      await tester.tap(find.text('Reload data'));
      await loaded(tester);
      expect(fixture.writes.length, 1);
      expect(find.byType(AdminMutationDialog), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('account history paginates on a narrow screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    fixture.events.addAll([
      for (var i = 2; i <= 8; i++)
        {
          ...fixture.events.first,
          'id': 'event-$i',
          'reason': 'History reason $i',
        },
    ]);
    await tester.pumpWidget(
      app(
        scale: 1.8,
        child: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => AdminUserDetails(
                  id: 'member',
                  identity: const AdminIdentity(
                    id: 'self',
                    role: 'ADMIN',
                    permissions: {'users:read', 'users:manage', 'audit:read'},
                  ),
                  onAccessError: (_) async => false,
                ),
              ),
              child: const Text('Open account'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open account'));
    await loaded(tester);
    final next = find.widgetWithText(OutlinedButton, 'Next');
    await tester.ensureVisible(next);
    await tester.pumpAndSettle();
    await tester.tap(next);
    await loaded(tester);
    expect(
      fixture.calls
          .lastWhere((r) => r.url.path.endsWith('/admin/audit-logs'))
          .url
          .queryParameters,
      containsPair('page', '2'),
    );
    expect(find.text('Reason: History reason 8'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'SUPER_ADMIN changes roles with a reason and preserves account filters across navigation',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app());
      await loaded(tester);
      await section(tester, 'Accounts');
      await tester.enterText(
        find.widgetWithText(TextField, 'Search name, email or ID'),
        'Member',
      );
      await tester.pump(const Duration(milliseconds: 350));
      await loaded(tester);
      await tester.tap(find.byTooltip('Actions for Member fixture'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change role'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(fixture.writes, isEmpty);
      await tester.tap(find.text('USER').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('ADMIN').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason for change'),
        'Approved operator access',
      );
      await tester.tap(find.text('Confirm'));
      await loaded(tester);
      expect(fixture.writes.single, containsPair('role', 'ADMIN'));
      expect(
        fixture.writes.single,
        containsPair('reason', 'Approved operator access'),
      );
      await section(tester, 'Operations overview');
      await section(tester, 'Accounts');
      expect(find.text('Member'), findsOneWidget);
      expect(
        fixture.calls
            .where((request) => request.url.path.endsWith('/admin/users'))
            .last
            .url
            .queryParameters['search'],
        'Member',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'ADMIN actions respect target roles and unknown outcomes cannot be resent',
    (tester) async {
      fixture.role = 'ADMIN';
      fixture.users[0]['role'] = 'ADMIN';
      fixture.uncertain = true;
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app());
      await loaded(tester);
      await section(tester, 'Accounts');
      await tester.tap(find.byTooltip('Actions for Other admin fixture'));
      await tester.pumpAndSettle();
      expect(find.text('Suspend account'), findsNothing);
      expect(find.text('Change role'), findsNothing);
      await tester.tap(find.text('Account details'));
      await loaded(tester);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Actions for Member fixture'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suspend account'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason for change'),
        'Account review',
      );
      await tester.tap(find.text('Confirm'));
      await loaded(tester);
      expect(find.text('Check the result'), findsOneWidget);
      expect(fixture.writes.length, 1);
      expect(
        tester
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Reason for change'),
            )
            .enabled,
        false,
      );
      await tester.tap(find.text('Check the result'));
      await loaded(tester);
      expect(fixture.writes.length, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'revocation clears cached records and closes open forms on resume',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app());
      await loaded(tester);
      await section(tester, 'Accounts');
      await tester.tap(find.byTooltip('Actions for Member fixture'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suspend account'));
      await tester.pumpAndSettle();
      fixture.allowed = false;
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await loaded(tester);
      expect(find.text('Member fixture'), findsNothing);
      expect(find.byType(TextFormField), findsNothing);
      expect(
        find.text('You do not have access to the management portal'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'system categories, rates and audit views use validated API payloads',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app());
      await loaded(tester);
      await section(tester, 'System categories');
      expect(find.text('Parent category: Food template'), findsOneWidget);
      await tester.tap(find.text('Create root category'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Category name'),
        'Travel template',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason for change'),
        'Approved taxonomy',
      );
      await tester.tap(find.text('Confirm'));
      await loaded(tester);
      expect(fixture.writes.last, containsPair('name', 'Travel template'));
      await section(tester, 'Exchange rates');
      await tester.tap(find.text('Set exchange rate'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Exchange rates'),
        '0.123456',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason for change'),
        'Reviewed conversion rate',
      );
      await tester.tap(find.text('Confirm'));
      await loaded(tester);
      expect(fixture.writes.last, containsPair('rate', .123456));
      expect(
        fixture.writes.last,
        containsPair('reason', 'Reviewed conversion rate'),
      );
      expect(fixture.writes.last, containsPair('path', 'admin/exchange-rates'));
      await section(tester, 'Admin audit log');
      await tester.tap(find.text('Account role changed'));
      await tester.pumpAndSettle();
      expect(find.text('Reason: Approved access review'), findsOneWidget);
      expect(find.text('Before'), findsOneWidget);
      expect(find.text('After'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'rate edits preserve the pair and date, validate precision, and lock stale writes',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app());
      await loaded(tester);
      await section(tester, 'Exchange rates');
      await tester.tap(find.text('Edit exchange rate'));
      await tester.pumpAndSettle();
      for (final field in tester.widgetList<DropdownButtonFormField<String>>(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(DropdownButtonFormField<String>),
        ),
      )) {
        expect(field.onChanged, isNull);
      }
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Exchange rates'),
        '1.1234567',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason for change'),
        'Reviewed quote',
      );
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(fixture.writes, isEmpty);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Exchange rates'),
        '25001.123456',
      );
      fixture.conflict = true;
      await tester.tap(find.text('Confirm'));
      await loaded(tester);
      expect(fixture.writes.single, containsPair('fromCurrency', 'USD'));
      expect(fixture.writes.single, containsPair('toCurrency', 'VND'));
      expect(
        fixture.writes.single,
        containsPair('effectiveDate', '2026-12-05'),
      );
      expect(
        fixture.writes.single,
        containsPair('expectedUpdatedAt', '2026-12-05T08:00:00.000Z'),
      );
      expect(
        find.text('The exchange rate has changed. Please reload the data.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Exchange rates'),
            )
            .enabled,
        false,
      );
      await tester.tap(find.text('Reload data'));
      await loaded(tester);
      expect(fixture.writes, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'rate history paginates beyond 200 rows and currency filters reset the page',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      fixture.rates.addAll(
        List.generate(
          204,
          (index) => {
            ...fixture.rates.first,
            'id': 'history-$index',
            'fromCurrency': 'EUR',
          },
        ),
      );
      await tester.pumpWidget(app());
      await loaded(tester);
      await section(tester, 'Exchange rates');
      expect(find.text('205 records · Page 1/11'), findsOneWidget);
      await tester.ensureVisible(find.widgetWithText(OutlinedButton, 'Next'));
      await tester.tap(find.widgetWithText(OutlinedButton, 'Next'));
      await loaded(tester);
      expect(
        fixture.calls
            .lastWhere((r) => r.url.path.endsWith('/admin/exchange-rates'))
            .url
            .queryParameters['page'],
        '2',
      );
      final source = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Source currency',
      );
      await tester.ensureVisible(source);
      await tester.tap(source);
      await tester.pumpAndSettle();
      await tester.tap(find.text('USD').last);
      await loaded(tester);
      final query = fixture.calls
          .lastWhere((r) => r.url.path.endsWith('/admin/exchange-rates'))
          .url
          .queryParameters;
      expect(query['page'], '1');
      expect(query['from'], 'USD');
      expect(find.text('1 records · Page 1/1'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'system category menus create children, edit presentation and archive or restore with versions',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app());
      await loaded(tester);
      await section(tester, 'System categories');
      await tester.tap(find.byTooltip('Actions for Food template'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create subcategory'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Category name'),
        'Lunch template',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason for change'),
        'Extend taxonomy',
      );
      await tester.tap(find.text('Confirm'));
      await loaded(tester);
      expect(fixture.writes.last, containsPair('parentId', 'root'));
      expect(fixture.writes.last, containsPair('type', 'EXPENSE'));
      await tester.tap(find.byTooltip('Actions for Food template'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit system category'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Category name'),
        'Food revised',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason for change'),
        'Clarify category',
      );
      await tester.tap(find.text('Confirm'));
      await loaded(tester);
      expect(
        fixture.writes.last,
        containsPair('expectedUpdatedAt', '2026-12-05T08:00:00.000Z'),
      );
      expect(fixture.writes.last.containsKey('type'), false);
      for (final action in ['Archive category', 'Restore category']) {
        await tester.tap(find.byTooltip('Actions for Food revised'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Reason for change'),
          'Taxonomy review',
        );
        await tester.tap(find.text('Confirm'));
        await loaded(tester);
        expect(
          fixture.writes.last,
          containsPair('isArchived', action == 'Archive category'),
        );
        expect(
          fixture.writes.last,
          containsPair('expectedUpdatedAt', '2026-12-05T08:00:00.000Z'),
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'a late account response cannot restore data after access is lost',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app());
      await loaded(tester);
      final pending = Completer<http.Response>();
      fixture.pendingUsers = pending;
      await tester.tap(find.widgetWithText(ListTile, 'Accounts'));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(
        fixture.calls.any(
          (request) => request.url.path.endsWith('/admin/users'),
        ),
        true,
      );
      fixture.allowed = false;
      await tester.tap(find.byTooltip('Refresh'));
      await loaded(tester);
      pending.complete(
        response({
          'data': fixture.users,
          'meta': {'page': 1, 'limit': 20, 'total': 3, 'totalPages': 1},
        }),
      );
      await loaded(tester);
      expect(find.text('Member fixture'), findsNothing);
      expect(
        find.text('You do not have access to the management portal'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'period selection, outage retry, auto refresh and localized rate parsing',
    (tester) async {
      fixture.unavailable = true;
      await tester.pumpWidget(app());
      await loaded(tester);
      expect(find.text('Retry'), findsOneWidget);
      fixture.unavailable = false;
      await tester.tap(find.text('Retry'));
      await loaded(tester);
      await tester.tap(find.text('Last 7 days'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Last 30 days').last);
      await loaded(tester);
      expect(
        fixture.calls
            .where((request) => request.url.path.endsWith('/operations'))
            .last
            .url
            .queryParameters['days'],
        '30',
      );
      final reads = fixture.calls.length;
      await tester.pump(const Duration(minutes: 1));
      await loaded(tester);
      expect(fixture.calls.length, greaterThan(reads));
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(
          CheckedPopupMenuItem<String>,
          'Refresh every minute',
        ),
      );
      await tester.pumpAndSettle();
      final pausedReads = fixture.calls.length;
      await tester.pump(const Duration(minutes: 1));
      await loaded(tester);
      expect(fixture.calls.length, pausedReads);
      late BuildContext localeContext;
      await tester.pumpWidget(
        app(
          language: 'vi',
          child: Builder(
            builder: (context) {
              localeContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(parseAdminRate(localeContext, '25.000,123456'), 25000.123456);
      expect(parseAdminRate(localeContext, '0,000001'), .000001);
      expect(parseAdminRate(localeContext, '1,1234567'), null);
      expect(parseAdminRate(localeContext, '-1'), null);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
