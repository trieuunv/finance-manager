import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/services/app_preferences.dart';
import 'core/theme/app_theme.dart';
import 'core/localization/app_strings.dart';
import 'core/network/app_failure.dart';
import 'presentation/screens/onboarding_screen.dart';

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
  try {
    await NotificationCoordinator.shared.initialize();
  } catch (_) {
    /* Reminders are optional at startup. */
  }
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
    return ListenableBuilder(
      listenable: AppPreferences.shared,
      builder: (context, _) => MaterialApp(
        navigatorKey: authNavigatorKey,
        builder: (_, child) => AmountPrivacyScope(child: child!),
        title: 'Finance Manager',
        debugShowCheckedModeBanner: false,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        themeMode: AppPreferences.shared.themeMode,
        locale: AppPreferences.shared.locale,
        supportedLocales: const [Locale('vi'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const AuthSplashWrapper(),
      ),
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
      await AppPreferences.shared.load();
      await AmountPrivacy.load();
      if (await ApiClient.shared.restoreSession()) {
        final token = await StorageService.getToken();
        final user = await AuthApiService.getMe(token!);
        await StorageService.saveUser(user);
        await AppPreferences.shared.useAccountDefaults(
          language: user.language,
          currency: user.baseCurrency,
        );
        try {
          await NotificationCoordinator.shared.start(user.id);
        } catch (_) {
          /* Auth restoration stays available when reminders are offline. */
        }
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => user.onboardingCompleted
                ? HomeScreen(user: user)
                : OnboardingScreen(user: user),
          ),
        );
        return;
      }
    } catch (error) {
      if (mounted) {
        setState(() => _authError = errorMessage(context, error));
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
                      child: Text(context.tr('Thử lại')),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
