import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

abstract class NotificationGateway {
  bool get canSchedule;
  Future<void> initialize(void Function(Map<String, dynamic>) onTap);
  Future<String> permission({bool request = false});
  Future<String> deviceTimeZone();
  Future<void> cancelPending();
  Future<void> cancelAll();
  Future<void> schedule(Map<String, dynamic> event, String zone);
  Future<void> show(Map<String, dynamic> event);
}

class PlatformNotificationGateway implements NotificationGateway {
  final plugin = FlutterLocalNotificationsPlugin();
  @override
  bool get canSchedule => !kIsWeb && ![TargetPlatform.linux, TargetPlatform.fuchsia].contains(defaultTargetPlatform);
  static const details = NotificationDetails(
    android: AndroidNotificationDetails('finance_reminders', 'Nhắc việc tài chính', channelDescription: 'Lời nhắc đã bật trong Finance Manager', importance: Importance.defaultImportance, priority: Priority.defaultPriority),
    iOS: DarwinNotificationDetails(threadIdentifier: 'finance_reminders'),
    macOS: DarwinNotificationDetails(threadIdentifier: 'finance_reminders'),
    linux: LinuxNotificationDetails(),
    windows: WindowsNotificationDetails(),
  );

  @override
  Future<void> initialize(void Function(Map<String, dynamic>) onTap) async {
    tzdata.initializeTimeZones();
    void response(NotificationResponse response) {
      try {
        if (response.payload != null) onTap(jsonDecode(response.payload!) as Map<String, dynamic>);
      } catch (_) { /* An invalid/deprecated payload never becomes a route. */ }
    }
    await plugin.initialize(settings: const InitializationSettings(
      android: AndroidInitializationSettings('@drawable/ic_notification'),
      iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      macOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      linux: LinuxInitializationSettings(defaultActionName: 'Mở Finance Manager'),
      windows: WindowsInitializationSettings(appName: 'Finance Manager', appUserModelId: 'FinanceManager.PersonalFinance.App', guid: '9299b349-b2af-4ed0-8259-5d75a988e497'),
      web: WebInitializationSettings(),
    ), onDidReceiveNotificationResponse: response);
    final launch = await plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true && launch?.notificationResponse != null) response(launch!.notificationResponse!);
  }

  @override
  Future<String> permission({bool request = false}) async {
    if (kIsWeb) {
      final web = plugin.resolvePlatformSpecificImplementation<WebFlutterLocalNotificationsPlugin>();
      if (request) await web?.requestNotificationsPermission();
      return switch (web?.permissionStatus.name) { 'granted' => 'granted', 'denied' => 'denied', _ => 'notDetermined' };
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      final android = plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (request) await android?.requestNotificationsPermission();
      return await android?.areNotificationsEnabled() == true ? 'granted' : 'denied';
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final ios = plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      if (request) await ios?.requestPermissions(alert: true, badge: true, sound: true);
      final state = await ios?.checkPermissions();
      return state?.isProvisionalEnabled == true ? 'provisional' : state?.isEnabled == true ? 'granted' : 'denied';
    }
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      final mac = plugin.resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>();
      if (request) await mac?.requestPermissions(alert: true, badge: true, sound: true);
      final state = await mac?.checkPermissions();
      return state?.isEnabled == true ? 'granted' : 'denied';
    }
    if (defaultTargetPlatform == TargetPlatform.linux || defaultTargetPlatform == TargetPlatform.fuchsia) return 'unsupported';
    // Desktop notification centers have no equivalent per-app permission API in the plugin.
    final prefs = await SharedPreferences.getInstance();
    if (request) await prefs.setBool('desktop_notification_opt_in', true);
    return prefs.getBool('desktop_notification_opt_in') == true ? 'granted' : 'notDetermined';
  }

  @override
  Future<String> deviceTimeZone() async => (await FlutterTimezone.getLocalTimezone()).identifier;
  @override
  Future<void> cancelPending() => plugin.cancelAllPendingNotifications();
  @override
  Future<void> cancelAll() => plugin.cancelAll();
  String payload(Map<String, dynamic> event) => jsonEncode({'eventKey': event['eventKey'], 'userId': event['userId']});
  @override
  Future<void> schedule(Map<String, dynamic> event, String zone) async {
    if (!canSchedule) return;
    await plugin.zonedSchedule(id: event['localId'] as int,
      scheduledDate: tz.TZDateTime.from(DateTime.parse(event['deliverAt'] as String), tz.getLocation(zone)),
      notificationDetails: details, androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: 'Finance Manager', body: 'Bạn có lời nhắc mới. Mở ứng dụng để xem chi tiết.', payload: payload(event));
  }
  @override
  Future<void> show(Map<String, dynamic> event) => plugin.show(id: event['localId'] as int,
    title: 'Finance Manager', body: 'Bạn có lời nhắc mới. Mở ứng dụng để xem chi tiết.', notificationDetails: details, payload: payload(event));
}
