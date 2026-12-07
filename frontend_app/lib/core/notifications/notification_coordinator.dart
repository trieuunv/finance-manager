import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/services/notification_api_service.dart';
import '../services/storage_service.dart';
import 'notification_gateway.dart';
import 'firebase_notifications.dart';
import 'browser_notification_events.dart' if (dart.library.js_interop) 'browser_notification_events_web.dart';

String notificationUuid() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64; bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

class NotificationCoordinator {
  NotificationCoordinator({NotificationGateway? gateway, FirebaseNotifications? firebase})
    : gateway = gateway ?? PlatformNotificationGateway(), firebase = firebase ?? FirebaseNotifications();
  static NotificationCoordinator shared = NotificationCoordinator();
  final NotificationGateway gateway;
  final FirebaseNotifications firebase;
  final unread = ValueNotifier<int>(0);
  String permissionState = 'notDetermined';
  String? statusMessage;
  String? userId;
  String? _installation;
  Future<void>? _initializing;
  Future<void>? _syncing;
  int _syncEpoch = 0;
  Timer? _timer;
  bool _initialized = false;
  Map<String, dynamic>? _pending;
  void Function(Map<String, dynamic>)? onOpen;
  VoidCallback? onForegroundAlert;
  final _foregroundKeys = <String>{};
  Future<dynamic> Function(String, {String method, Map<String, dynamic>? body}) request = NotificationApiService.request;

  Future<void> initialize() async {
    if (_initialized) return;
    if (_initializing != null) return _initializing!;
    _initializing = _initialize();
    try { await _initializing; } finally { _initializing = null; }
  }
  Future<void> _initialize() async {
    try {
      await gateway.initialize(receiveTap);
      _initialized = true;
      if (kIsWeb) initializeBrowserNotificationEvents(receiveTap, (event) => unawaited(receiveForeground(event)));
      try { await firebase.initialize(onTap: receiveTap, onForeground: (event) => unawaited(receiveForeground(event)), onTokenRefresh: () => unawaited(sync())); } catch (_) { /* Local reminders remain usable without push configuration. */ }
    } catch (_) { statusMessage = 'Thông báo ngoài ứng dụng chưa sẵn sàng trên thiết bị này. Hộp thông báo vẫn dùng được.'; }
  }
  Future<String> installationId() async {
    if (_installation != null) return _installation!;
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString('notification_installation_id');
    _installation = existing ?? notificationUuid();
    if (existing == null) await prefs.setString('notification_installation_id', _installation!);
    return _installation!;
  }
  String get platform => kIsWeb ? 'web' : defaultTargetPlatform.name;

  Future<void> start(String id) async {
    if (userId != null && userId != id) await clearLocal();
    userId = id;
    await initialize();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString('notification_last_user') != id) {
        await gateway.cancelAll();
        await firebase.resetToken();
        await prefs.setString('notification_last_user', id);
      }
    } catch (_) { /* Notification failures cannot block sign-in. */ }
    await sync();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => unawaited(sync()));
    deliverPending();
  }

  Future<void> sync() async {
    if (userId == null || await StorageService.getToken() == null) return;
    if (_syncing != null) return _syncing!;
    _syncing = _sync();
    try { await _syncing; } catch (_) { statusMessage = 'Chưa đồng bộ được thông báo. Sẽ thử lại khi có kết nối.'; }
    finally { _syncing = null; }
  }

  Future<void> _sync() async {
    final epoch = _syncEpoch;
    final owner = userId;
    final priorLocalKeys = owner == null ? <String>[] : (await SharedPreferences.getInstance()).getStringList('notification_local_$owner') ?? [];
    var scheduledLocalKeys = <String>[];
    var settings = Map<String, dynamic>.from(await request('settings') as Map);
    if (settings['followDeviceTimeZone'] == true && _initialized) {
      try {
        final zone = kIsWeb ? browserDeviceTimeZone() : await gateway.deviceTimeZone();
        if (zone != settings['timeZone']) settings = Map<String, dynamic>.from(await request('settings', method: 'PUT', body: {'revision': settings['revision'], 'timeZone': zone}) as Map);
      } catch (_) { /* Keep the explicit server zone if the platform cannot detect one. */ }
    }
    if (owner != userId || epoch != _syncEpoch) return;
    if (_initialized) permissionState = await gateway.permission();
    String? token;
    final allowed = ['granted', 'provisional'].contains(permissionState);
    if (allowed) { try { token = await firebase.token(); } catch (_) { /* APNs/FCM may not be configured yet. */ } }
    final installation = await installationId();
    await request('device', method: 'PUT', body: {'installationId': installation, 'platform': platform, 'permission': _initialized ? permissionState : 'unsupported', 'token': ?token});
    if (owner != userId || epoch != _syncEpoch) return;
    if (_initialized) {
      await gateway.cancelPending();
      if (allowed && settings['enabled'] == true && gateway.canSchedule) {
        final plan = Map<String, dynamic>.from(await request('plan') as Map);
        final keys = <String>[];
        for (final raw in plan['items'] as List) {
          if (owner != userId || epoch != _syncEpoch) return;
          final event = Map<String, dynamic>.from(raw as Map);
          try { await gateway.schedule(event, plan['timeZone'] as String); keys.add(event['eventKey'] as String); }
          catch (_) { statusMessage = 'Một số lịch nhắc chưa được thiết bị chấp nhận. Hãy kiểm tra cài đặt thông báo của hệ điều hành.'; }
        }
        scheduledLocalKeys = keys;
        if (owner != userId || epoch != _syncEpoch) return;
        await request('local-coverage', method: 'PUT', body: {'installationId': installation, 'revision': plan['revision'], 'eventKeys': keys});
      }
    }
    final inbox = Map<String, dynamic>.from(await request('inbox') as Map);
    if (owner != userId || epoch != _syncEpoch) return;
    if (_initialized && allowed && settings['enabled'] == true && gateway.canSchedule) {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final stillRelevant = (inbox['items'] as List).where((raw) {
        final event = Map<String, dynamic>.from(raw as Map);
        return priorLocalKeys.contains(event['eventKey']) && event['canNotify'] == true && event['readAt'] == null && DateTime.parse(event['scheduledFor'] as String).isAfter(now.subtract(const Duration(hours: 24)));
      }).map((raw) => (raw as Map)['eventKey'] as String);
      await prefs.setStringList('notification_local_$owner', {...stillRelevant, ...scheduledLocalKeys}.toList());
    }
    unread.value = inbox['unreadCount'] as int? ?? 0;
    // Polling provides a foreground fallback; an OS-scheduled occurrence is never shown a second time.
    if (allowed && _initialized && settings['enabled'] == true) {
      final prefs = await SharedPreferences.getInstance();
      final shown = prefs.getStringList('notification_seen_$owner')?.toSet() ?? <String>{};
      for (final raw in inbox['items'] as List) {
        final event = Map<String, dynamic>.from(raw as Map);
        if (event['canNotify'] != true) continue;
        if (event['readAt'] != null || DateTime.parse(event['deliverAt'] as String).isAfter(DateTime.now())) continue;
        if (shown.contains(event['eventKey'])) continue;
        if (_foregroundKeys.contains(event['eventKey'])) { shown.add(event['eventKey'] as String); continue; }
        // Time-based categories already scheduled on this device are recorded during reconciliation.
        final localKeys = prefs.getStringList('notification_local_$owner') ?? [];
        if (localKeys.contains(event['eventKey'])) { shown.add(event['eventKey'] as String); continue; }
        final claim = await request('claim-display', method: 'POST', body: {'eventKey': event['eventKey'], 'installationId': installation}) as Map;
        if (claim['claimed'] == true) await gateway.show(event);
        shown.add(event['eventKey'] as String);
      }
      await prefs.setStringList('notification_seen_$owner', shown.toList().reversed.take(1000).toList().reversed.toList());
    }
  }

  Future<void> requestPermission() async {
    await initialize();
    if (!_initialized) return;
    permissionState = await gateway.permission(request: true);
    await sync();
  }
  Future<void> beforeMutation() async {
    _syncEpoch++;
    if (_initialized) await gateway.cancelPending();
    final owner = userId;
    if (owner == null) return;
    try {
      await request('local-coverage', method: 'PUT', body: {
        'installationId': await installationId(),
        'revision': (await request('settings') as Map)['revision'],
        'eventKeys': <String>[],
      });
    } catch (_) { /* A settings/source mutation still proceeds when the device is offline. */ }
  }
  Future<void> forceSync() async {
    final previous = _syncing;
    if (previous != null) { try { await previous; } catch (_) {} }
    _syncing = null;
    await sync();
  }
  void receiveTap(Map<String, dynamic> event) {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(event['eventKey']?.toString() ?? '') || event['userId'] is! String) return;
    _pending = {'eventKey': event['eventKey'], 'userId': event['userId']};
    deliverPending();
  }
  void deliverPending() {
    if (_pending == null || userId == null || onOpen == null) return;
    final pending = _pending!; _pending = null;
    if (pending['userId'] == userId) onOpen!(pending);
  }
  Future<void> receiveForeground(Map<String, dynamic> data) async {
    if (data['userId'] != userId || !_initialized || !['granted', 'provisional'].contains(permissionState)) return;
    final key = data['eventKey'];
    if (key is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(key)) return;
    try {
      // The inbox is authoritative for current ownership, cancellation, quiet hours and privacy.
      _foregroundKeys.add(key);
      await sync();
      final inbox = await request('inbox') as Map;
      final event = (inbox['items'] as List).cast<Map>().where((item) => item['eventKey'] == key).firstOrNull;
      if (event != null && event['canNotify'] == true && event['readAt'] == null && !DateTime.parse(event['deliverAt'] as String).isAfter(DateTime.now())) {
        onForegroundAlert?.call();
      } else {
        _foregroundKeys.remove(key);
      }
    } catch (_) { /* No unverified push payload is ever displayed directly. */ }
  }
  Future<void> clearLocal() async {
    final previousUser = userId;
    _syncEpoch++;
    userId = null; _pending = null; _timer?.cancel(); _timer = null; unread.value = 0; _foregroundKeys.clear();
    if (previousUser != null) {
      try { await request('device/${await installationId()}', method: 'DELETE').timeout(const Duration(seconds: 3)); } catch (_) { /* Session revocation also disables its push devices. */ }
    }
    try { await gateway.cancelAll().timeout(const Duration(seconds: 3)); } catch (_) { /* Unsupported channels must not block logout. */ }
    try { await firebase.resetToken().timeout(const Duration(seconds: 3)); } catch (_) { /* The backend also gates delivery by the session. */ }
  }
}
