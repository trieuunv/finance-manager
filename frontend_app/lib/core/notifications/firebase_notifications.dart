import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

FirebaseOptions? notificationFirebaseOptions() {
  const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  const appId = String.fromEnvironment('FIREBASE_APP_ID');
  const sender = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  const project = String.fromEnvironment('FIREBASE_PROJECT_ID');
  const authDomain = String.fromEnvironment('FIREBASE_AUTH_DOMAIN');
  const iosBundleId = String.fromEnvironment('FIREBASE_IOS_BUNDLE_ID');
  if ([apiKey, appId, sender, project].any((value) => value.isEmpty)) return null;
  return FirebaseOptions(apiKey: apiKey, appId: appId, messagingSenderId: sender, projectId: project,
    authDomain: authDomain.isEmpty ? null : authDomain, iosBundleId: iosBundleId.isEmpty ? null : iosBundleId);
}

@pragma('vm:entry-point')
Future<void> financeMessagingBackground(RemoteMessage message) async {
  // A notification payload is already rendered by the OS. Showing it again here would duplicate it.
  final options = notificationFirebaseOptions();
  if (options == null) return;
  if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: options);
}

class FirebaseNotifications {
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool configured = false;
  bool get supported => kIsWeb || [TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS].contains(defaultTargetPlatform);
  Future<void> initialize({required void Function(Map<String, dynamic>) onTap, required void Function(Map<String, dynamic>) onForeground, required VoidCallback onTokenRefresh}) async {
    final options = notificationFirebaseOptions();
    if (!supported || options == null || configured) return;
    if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: options);
    FirebaseMessaging.onBackgroundMessage(financeMessagingBackground);
    await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(alert: false, badge: false, sound: false);
    _subscriptions.add(FirebaseMessaging.onMessage.listen((message) => onForeground(message.data)));
    _subscriptions.add(FirebaseMessaging.onMessageOpenedApp.listen((message) => onTap(message.data)));
    // The delivery backend uses FCM tokens. onRegistered emits installation IDs,
    // so switching to it requires a coordinated backend delivery migration.
    // ignore: deprecated_member_use
    _subscriptions.add(FirebaseMessaging.instance.onTokenRefresh.listen((_) => onTokenRefresh()));
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) onTap(initial.data);
    configured = true;
  }
  Future<String?> token() async {
    if (!configured) return null;
    const vapid = String.fromEnvironment('FIREBASE_VAPID_KEY');
    // Keep returning the registration token expected by firebase-admin.send().
    // ignore: deprecated_member_use
    return FirebaseMessaging.instance.getToken(vapidKey: kIsWeb && vapid.isNotEmpty ? vapid : null);
  }
  Future<void> resetToken() async {
    if (configured) {
      // Match the legacy token lifecycle until backend delivery is migrated.
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    }
  }
}
