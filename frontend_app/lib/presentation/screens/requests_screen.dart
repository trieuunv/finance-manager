import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../admin/admin_widgets.dart';
import '../requests/requests_panel.dart';
import 'profile_screen.dart';

class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key});
  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen>
    with WidgetsBindingObserver {
  int _revision = 0;
  bool _accessLost = false;

  Future<bool> _accessError(Object error) async {
    if (!mounted) return false;
    final screenRoute = ModalRoute.of(context);
    if (screenRoute != null) {
      Navigator.of(context).popUntil((route) => route == screenRoute);
    }
    if (mounted) setState(() => _accessLost = true);
    return false;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      setState(() => _revision++);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.tr('Yêu cầu của tôi')),
      actions: [
        IconButton(
          tooltip: context.tr('Hồ sơ cá nhân'),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ProfileScreen()),
          ),
          icon: const Icon(Icons.manage_accounts_outlined),
        ),
        IconButton(
          tooltip: context.tr('Làm mới'),
          onPressed: () => setState(() => _revision++),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: _accessLost
          ? Center(child: Text(context.tr('Vui lòng đăng nhập lại')))
          : RequestsPanel(
              revision: _revision,
              onAccessError: _accessError,
              onChanged: (outcome) async {
                if (mounted &&
                    outcome != null &&
                    outcome != AdminMutationOutcome.cancelled) {
                  setState(() => _revision++);
                }
              },
            ),
    ),
  );
}
