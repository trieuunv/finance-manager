import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';

import 'package:flutter/material.dart';

import '../../core/services/storage_service.dart';
import '../../data/models/user_model.dart';
import '../tabs/budgets_tab.dart';
import '../tabs/dashboard_tab.dart';
import '../tabs/reports_tab.dart';
import '../tabs/transactions_tab.dart';
import '../tabs/wallets_tab.dart';
import '../widgets/add_transaction_modal.dart';
import 'login_screen.dart';
import 'profile_screen.dart';
import 'security_screen.dart';
import '../../core/network/api_client.dart';
import '../../core/services/amount_privacy.dart';
import '../../core/notifications/notification_coordinator.dart';
import '../../data/services/notification_api_service.dart';
import 'notifications_screen.dart';
import 'categories_screen.dart';
import 'admin_portal_screen.dart';
import 'requests_screen.dart';
import 'savings_goals_screen.dart';
import 'debts_loans_screen.dart';
import 'split_bills_screen.dart';
import 'tags_screen.dart';
import 'recurring_transactions_screen.dart';

class HomeScreen extends StatefulWidget {
  final UserModel user;

  const HomeScreen({super.key, required this.user});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late UserModel _user = widget.user;
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    final coordinator = NotificationCoordinator.shared;
    coordinator.onForegroundAlert = () {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('Bạn có thông báo mới.'))),
        );
      }
    };
    coordinator.onOpen = (payload) =>
        _openNotification(payload['eventKey'] as String);
    coordinator.deliverPending();
  }

  Future<void> _openNotification(String key) async {
    try {
      final target = await NotificationApiService.request(
        'open',
        method: 'POST',
        body: {'eventKey': key},
      ) as Map;
      if (!mounted) return;
      final category = target['category'];
      if (category == 'ENTRY') {
        setState(() => _currentIndex = 0);
        return;
      }
      if (category == 'BUDGET') {
        setState(() => _currentIndex = 3);
        return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => NotificationSourceScreen(
            target: Map<String, dynamic>.from(target),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(context, e))));
      }
    }
  }

  Future<void> _handleLogout(BuildContext context) async {
    await NotificationCoordinator.shared.clearLocal();
    final revoked = await ApiClient.shared.logout();
    if (!context.mounted) return;

    if (!revoked) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Đã đăng xuất trên thiết bị. Khi có mạng, hãy thu hồi phiên này trong mục Bảo mật.',
            ),
          ),
        ),
      );
    }
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => LoginScreen()),
      (route) => false,
    );
  }

  void _openAddTransactionModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddTransactionModal(onTransactionAdded: () {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final amountsHidden = AmountPrivacy.watch(context);
    final List<Widget> tabs = [
      DashboardTab(user: _user, onOpenAddTransaction: _openAddTransactionModal),
      TransactionsTab(),
      WalletsTab(),
      BudgetsTab(),
      ReportsTab(),
    ];

    final destinations = [
      (Icons.home_outlined, 'Trang chủ'),
      (Icons.receipt_long_outlined, 'Giao dịch'),
      (Icons.account_balance_wallet_outlined, 'Ví tiền'),
      (Icons.pie_chart_outline, 'Ngân sách'),
      (Icons.bar_chart, 'Báo cáo'),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 840;
        return Scaffold(
          appBar: AppBar(
            title: Text(
              'Finance Manager',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              IconButton(
                icon: Icon(
                  amountsHidden ? Icons.visibility_off : Icons.visibility,
                ),
                tooltip: context.tr('Hiện/ẩn số tiền'),
                onPressed: () => AmountPrivacy.setHidden(!amountsHidden),
              ),
              PopupMenuButton<String>(
                tooltip: context.tr('Tùy chọn'),
                onSelected: (action) async {
                  switch (action) {
                    case 'recurring':
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const RecurringTransactionsScreen(),
                        ),
                      );
                    case 'debts':
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const DebtsLoansScreen(),
                        ),
                      );
                    case 'split-bills':
                      await Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const SplitBillsScreen()),
                      );
                    case 'tags':
                      await Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const TagsScreen()),
                      );
                    case 'savings':
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const SavingsGoalsScreen(),
                        ),
                      );
                    case 'requests':
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const RequestsScreen(),
                        ),
                      );
                    case 'admin':
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AdminPortalScreen(),
                        ),
                      );
                    case 'notifications':
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => NotificationsScreen(userId: _user.id),
                        ),
                      );
                    case 'categories':
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const CategoriesScreen(),
                        ),
                      );
                    case 'security':
                      await Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => SecurityScreen()),
                      );
                    case 'profile':
                      await Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => ProfileScreen()),
                      );
                      final user = await StorageService.getUser();
                      if (mounted && user != null) setState(() => _user = user);
                    case 'logout':
                      await _handleLogout(context);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'recurring',
                    child: Text(context.tr('Giao dịch định kỳ')),
                  ),
                  PopupMenuItem(
                    value: 'split-bills',
                    child: Text(context.tr('Split bills and payments')),
                  ),
                  PopupMenuItem(
                    value: 'tags',
                    child: Text(context.tr('Manage tags')),
                  ),
                  PopupMenuItem(
                    value: 'debts',
                    child: Text(context.tr('Nợ và cho vay')),
                  ),
                  PopupMenuItem(
                    value: 'savings',
                    child: Text(context.tr('Mục tiêu tiết kiệm')),
                  ),
                  PopupMenuItem(
                    value: 'requests',
                    child: Text(context.tr('Yêu cầu của tôi')),
                  ),
                  if (_user.canOpenAdmin)
                    PopupMenuItem(
                      value: 'admin',
                      child: Text(context.tr('Cổng quản trị')),
                    ),
                  PopupMenuItem(
                    value: 'profile',
                    child: Text(context.tr('Hồ sơ cá nhân')),
                  ),
                  PopupMenuItem(
                    value: 'security',
                    child: Text(context.tr('Bảo mật và thiết bị')),
                  ),
                  PopupMenuItem(
                    value: 'notifications',
                    child: Text(context.tr('Thông báo và lịch nhắc')),
                  ),
                  PopupMenuItem(
                    value: 'categories',
                    child: Text(context.tr('Quản lý danh mục')),
                  ),
                  PopupMenuItem(
                    value: 'logout',
                    child: Text(context.tr('Đăng xuất')),
                  ),
                ],
              ),
            ],
          ),
          body: SafeArea(
            child: Row(
              children: [
                if (wide)
                  NavigationRail(
                    extended: constraints.maxWidth >= 1200,
                    scrollable: true,
                    selectedIndex: _currentIndex,
                    onDestinationSelected: (index) =>
                        setState(() => _currentIndex = index),
                    destinations: destinations
                        .map(
                          (item) => NavigationRailDestination(
                            icon: Icon(item.$1),
                            label: Text(context.tr(item.$2)),
                          ),
                        )
                        .toList(),
                  ),
                Expanded(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: 1100),
                      child: IndexedStack(index: _currentIndex, children: tabs),
                    ),
                  ),
                ),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton(
            tooltip: context.tr('Thêm giao dịch'),
            onPressed: _openAddTransactionModal,
            child: Icon(Icons.add),
          ),
          bottomNavigationBar: wide
              ? null
              : SafeArea(
                  child: Material(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: List.generate(
                          destinations.length,
                          (index) => SizedBox(
                            width: (constraints.maxWidth / 5).clamp(
                              88.0,
                              160.0,
                            ),
                            child: _buildNavItem(
                              index,
                              destinations[index].$1,
                              context.tr(destinations[index].$2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label) {
    final isSelected = _currentIndex == index;
    final color = isSelected
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.onSurfaceVariant;

    return Semantics(
      selected: isSelected,
      button: true,
      child: InkWell(
        onTap: () {
          setState(() {
            _currentIndex = index;
          });
        },
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: color, size: 22),
              SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
