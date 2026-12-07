import '../../core/services/amount_privacy.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/network/api_client.dart';
import '../../core/network/app_failure.dart';
import '../../data/models/admin_models.dart';
import '../../data/services/admin_api_service.dart';
import '../admin/admin_dashboard.dart';
import '../admin/admin_users.dart';
import '../admin/admin_categories.dart';
import '../admin/admin_rates.dart';
import '../admin/admin_audit.dart';
import '../admin/admin_monitoring.dart';
import '../admin/admin_widgets.dart';
import '../requests/requests_panel.dart';
import '../widgets/load_error.dart';

class AdminPortalScreen extends StatefulWidget {
  const AdminPortalScreen({super.key});
  @override
  State<AdminPortalScreen> createState() => _AdminPortalScreenState();
}

class _AdminPortalScreenState extends State<AdminPortalScreen>
    with WidgetsBindingObserver {
  AdminIdentity? _identity;
  Object? _error;
  bool _checking = true, _autoRefresh = true, _foreground = true;
  String _selected = 'overview';
  Set<String> _visited = {'overview'};
  int _revision = 0;
  Timer? _timer;
  Future<bool>? _checkFuture;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _authorize(refresh: false);
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_identity != null &&
          _autoRefresh &&
          _foreground &&
          mounted &&
          ModalRoute.of(context)?.isCurrent == true) {
        _authorize();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _authorize();
  }

  Future<bool> _authorize({bool refresh = true}) async {
    if (_checkFuture != null) return _checkFuture!;
    final future = _validate(refresh);
    _checkFuture = future;
    try {
      return await future;
    } finally {
      _checkFuture = null;
    }
  }

  Future<bool> _validate(bool refresh) async {
    if (!mounted) return false;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      if (!await ApiClient.shared.restoreSession()) {
        throw const AdminApiException(401, 'Vui lòng đăng nhập lại');
      }
      final identity = await AdminApiService.me();
      if (!mounted) return false;
      setState(() {
        if (_identity?.fingerprint != identity.fingerprint) {
          _selected = 'overview';
          _visited = {'overview'};
        }
        _identity = identity;
        if (refresh) _revision++;
        _checking = false;
      });
      return true;
    } catch (error) {
      if (mounted) {
        final portalRoute = ModalRoute.of(context);
        if (portalRoute != null) {
          Navigator.of(context).popUntil((route) => route == portalRoute);
        }
        setState(() {
          _identity = null;
          _error = error;
          _checking = false;
          _visited = {'overview'};
        });
      }
      return false;
    }
  }

  Future<bool> _accessError(Object error) => _authorize(refresh: false);
  Future<void> _changed(AdminMutationOutcome? result) async {
    if (result == null || result == AdminMutationOutcome.cancelled) return;
    if (await _authorize(refresh: false) && mounted) {
      setState(() => _revision++);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              result == AdminMutationOutcome.applied
                  ? 'Đã lưu thay đổi quản trị'
                  : 'Kiểm tra dữ liệu và nhật ký trước khi gửi lại.',
            ),
          ),
        ),
      );
    }
  }

  List<(String, IconData, String)> _sections(AdminIdentity identity) => [
    if (identity.can('overview:read'))
      ('overview', Icons.space_dashboard_outlined, 'Tổng quan vận hành'),
    if (identity.can('users:read'))
      ('users', Icons.people_outline, 'Tài khoản'),
    if (identity.can('requests:read'))
      ('requests', Icons.support_agent, 'Hỗ trợ và dữ liệu cá nhân'),
    if (identity.can('monitoring:read'))
      ('monitoring', Icons.monitor_heart_outlined, 'Giám sát hệ thống'),
    if (identity.can('categories:read'))
      ('categories', Icons.category_outlined, 'Danh mục hệ thống'),
    if (identity.can('rates:manage'))
      ('rates', Icons.currency_exchange, 'Tỷ giá'),
    if (identity.can('audit:read'))
      ('audit', Icons.history, 'Nhật ký quản trị'),
  ];
  Future<void> _select(String section) async {
    if (!await _authorize(refresh: false) || !mounted) return;
    if (!_sections(_identity!).any((item) => item.$1 == section)) return;
    setState(() {
      _selected = section;
      _visited.add(section);
    });
  }

  Widget _page(String section, AdminIdentity identity) => switch (section) {
    'requests' => RequestsPanel(
      identity: identity,
      revision: _revision,
      onAccessError: _accessError,
      onChanged: _changed,
    ),
    'monitoring' => AdminMonitoring(
      revision: _revision,
      onAccessError: _accessError,
    ),
    'users' => AdminUsers(
      identity: identity,
      revision: _revision,
      onAccessError: _accessError,
      onChanged: _changed,
    ),
    'categories' => AdminCategories(
      identity: identity,
      revision: _revision,
      onAccessError: _accessError,
      onChanged: _changed,
    ),
    'rates' => AdminRates(
      identity: identity,
      revision: _revision,
      onAccessError: _accessError,
      onChanged: _changed,
    ),
    'audit' => AdminAudit(revision: _revision, onAccessError: _accessError),
    _ => AdminDashboard(
      identity: identity,
      revision: _revision,
      onAccessError: _accessError,
      onNavigate: _select,
    ),
  };

  Widget _navigation(
    AdminIdentity identity,
    List<(String, IconData, String)> sections, {
    bool drawer = false,
  }) => SafeArea(
    child: SizedBox(
      width: 240,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.admin_panel_settings_outlined,
                  size: 32,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  'Finance Manager',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                AdminBadge(identity.role),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final section in sections)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      selected: _selected == section.$1,
                      selectedTileColor: Theme.of(context)
                          .colorScheme
                          .secondaryContainer,
                      leading: Icon(section.$2),
                      title: Text(context.tr(section.$3)),
                      onTap: () {
                        if (drawer) Navigator.pop(context);
                        _select(section.$1);
                      },
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              context.tr(
                _autoRefresh ? 'Tự cập nhật mỗi phút' : 'Cập nhật thủ công',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 1000;
      final identity = _identity;
      final sections = identity == null
          ? <(String, IconData, String)>[]
          : _sections(identity);
      return Scaffold(
        appBar: AppBar(
          title: Text(
            context.tr('Cổng quản trị'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              tooltip: context.tr('Hi?n/?n s? ti?n'),
              onPressed: () =>
                  AmountPrivacy.setHidden(!AmountPrivacy.hidden.value),
              icon: Icon(
                AmountPrivacy.watch(context)
                    ? Icons.visibility_off
                    : Icons.visibility,
              ),
            ),
            IconButton(
              tooltip: context.tr('Làm mới'),
              onPressed: _checking ? null : () => _authorize(),
              icon: const Icon(Icons.refresh),
            ),
            PopupMenuButton<String>(
              tooltip: context.tr('Tùy chọn'),
              onSelected: (value) {
                if (value == 'auto') {
                  setState(() => _autoRefresh = !_autoRefresh);
                }
                if (value == 'home') Navigator.maybePop(context);
              },
              itemBuilder: (_) => [
                CheckedPopupMenuItem(
                  value: 'auto',
                  checked: _autoRefresh,
                  child: Text(context.tr('Tự cập nhật mỗi phút')),
                ),
                PopupMenuItem(
                  value: 'home',
                  child: Text(context.tr('Về ứng dụng')),
                ),
              ],
            ),
          ],
        ),
        drawer: !wide && identity != null && !_checking
            ? Drawer(child: _navigation(identity, sections, drawer: true))
            : null,
        body: identity == null
            ? _checking
                  ? const Center(child: CircularProgressIndicator())
                  : _error is AdminApiException &&
                        (_error as AdminApiException).accessError
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.lock_outline, size: 48),
                            const SizedBox(height: 16),
                            Text(
                              context.tr(
                                'Bạn không có quyền truy cập cổng quản trị',
                              ),
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              errorMessage(context, _error!),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: () => _authorize(),
                              child: Text(
                                context.tr('Kiểm tra lại quyền truy cập'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : LoadError(error: _error!, onRetry: () => _authorize())
            : Stack(
                children: [
                  Offstage(
                    offstage: _checking,
                    child: Row(
                      key: ValueKey(identity.fingerprint),
                      children: [
                        if (wide) ...[
                          _navigation(identity, sections),
                          const VerticalDivider(width: 1),
                        ],
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.all(
                              constraints.maxWidth < 600 ? 16 : 28,
                            ),
                            child: IndexedStack(
                              index: sections
                                  .indexWhere(
                                    (section) => section.$1 == _selected,
                                  )
                                  .clamp(
                                    0,
                                    sections.isEmpty ? 0 : sections.length - 1,
                                  ),
                              children: [
                                for (final section in sections)
                                  KeyedSubtree(
                                    key: ValueKey(section.$1),
                                    child: _visited.contains(section.$1)
                                        ? _page(section.$1, identity)
                                        : const SizedBox.shrink(),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_checking)
                    const Center(child: CircularProgressIndicator()),
                ],
              ),
      );
    },
  );
}
