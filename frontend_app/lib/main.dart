import 'dart:async';
import 'package:flutter/material.dart';

import 'core/services/storage_service.dart';
import 'core/network/api_client.dart';
import 'core/services/amount_privacy.dart';
import 'data/services/auth_api_service.dart';
import 'presentation/screens/login_screen.dart';
import 'presentation/screens/home_screen.dart';
import 'core/notifications/notification_coordinator.dart';

final authNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationCoordinator.shared.initialize();
  runApp(const FinanceManagerApp());
}

class FinanceManagerApp extends StatelessWidget {
  const FinanceManagerApp({super.key});

  @override
  Widget build(BuildContext context) {
    ApiClient.onSessionExpired = () {
      unawaited(NotificationCoordinator.shared.clearLocal());
      authNavigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
      );
    };
    return MaterialApp(
      navigatorKey: authNavigatorKey,
      builder: (_, child) => AmountPrivacyScope(child: child!),
      title: 'Finance Manager',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0F172A),
        primarySwatch: Colors.blue,
        useMaterial3: true,
      ),
      home: const AuthSplashWrapper(),
    );
  }
}

class AuthSplashWrapper extends StatefulWidget {
  const AuthSplashWrapper({super.key});

  @override
  State<AuthSplashWrapper> createState() => _AuthSplashWrapperState();
}

class _AuthSplashWrapperState extends State<AuthSplashWrapper> {
  @override
  void initState() {
    super.initState();
    _checkInitialAuth();
  }

  String? _authError;
  Future<void> _checkInitialAuth() async {
    try {
      await AmountPrivacy.load();
      if (await ApiClient.shared.restoreSession()) {
        final token = await StorageService.getToken();
        final user = await AuthApiService.getMe(token!);
        await StorageService.saveUser(user);
        try { await NotificationCoordinator.shared.start(user.id); } catch (_) { /* Auth restoration stays available when reminders are offline. */ }
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => HomeScreen(user: user)),
        );
        return;
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _authError = 'Không thể khôi phục phiên an toàn. Hãy kiểm tra kết nối và kho bảo mật của thiết bị rồi thử lại.',
        );
      }
      return;
    }
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: _authError == null
            ? const CircularProgressIndicator(color: Color(0xFF38BDF8))
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_authError!),
                    TextButton(
                      onPressed: () {
                        setState(() => _authError = null);
                        _checkInitialAuth();
                      },
                      child: const Text('Thử lại'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
